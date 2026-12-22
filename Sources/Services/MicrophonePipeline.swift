import Accelerate
import AVFAudio
import Darwin
import Foundation
import os

/// A separate instance per tap keeps buffers from an old route out of a new session.
/// Only the tap writes slots. Only the serial analysis queue uses scratch and the FFT.
/// The slot lock and the result lock protect the two handoffs independently.
final class MicrophonePipeline: @unchecked Sendable {
    private struct Chunk {
        var samples: [Float]
        var count = 0
        var start: TimeInterval = 0

        init(capacity: Int) {
            samples = [Float](repeating: 0, count: capacity)
        }
    }

    static var now: TimeInterval { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }

    let sampleRate: Double
    private let slotLock = OSAllocatedUnfairLock()
    private var slots: [Chunk]
    private var head = 0
    private var pending = 0
    private let wake: DispatchSourceUserDataAdd
    private var scratch: Chunk
    private let analyzer: SpectrumAnalyzer
    private let results = OSAllocatedUnfairLock(initialState: [DetectorFrame]())

    init(sampleRate: Double) throws {
        self.sampleRate = sampleRate
        // The system can deliver different frame counts from the size requested.
        let capacity = Int(ceil(sampleRate / 2))
        slots = (0..<3).map { _ in Chunk(capacity: capacity) }
        scratch = Chunk(capacity: capacity)
        analyzer = try SpectrumAnalyzer(sampleRate: sampleRate)
        let queue = DispatchQueue(label: "audio.pulse.spectrum", qos: .userInitiated)
        wake = DispatchSource.makeUserDataAddSource(queue: queue)
        wake.setEventHandler { [weak self] in self?.drain() }
        wake.activate()
    }

    deinit { wake.cancel() }

    func install(on input: AVAudioInputNode) throws {
        let frames = AVAudioFrameCount(ceil(sampleRate / 10))
        // A nil format follows the node's hardware format during route transitions.
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            try input.installAudioTap(onBus: 0, bufferSize: frames, format: nil) { [self] buffer, when in
                guard buffer.format.commonFormat == .pcmFormatFloat32,
                      buffer.format.sampleRate == sampleRate, buffer.format.channelCount > 0
                else { return }
                buffer.withUnsafeAudioBufferList { list in
                    guard let data = list.pointee.mBuffers.mData else { return }
                    enqueue(data.assumingMemoryBound(to: Float.self), stride: buffer.stride,
                            count: Int(buffer.frameLength), when: when)
                }
            }
            return
        }
        #endif
        input.installTap(onBus: 0, bufferSize: frames, format: nil) { [self] buffer, when in
            guard buffer.format.sampleRate == sampleRate, buffer.format.channelCount > 0,
                  let channel = buffer.floatChannelData?[0] else { return }
            enqueue(channel, stride: buffer.stride, count: Int(buffer.frameLength), when: when)
        }
    }

    // Tap thread. No waiting for the consumer, no per-buffer work item or retained AV buffer.
    private func enqueue(_ channel: UnsafePointer<Float>, stride: Int, count: Int, when: AVAudioTime) {
        guard count > 0, stride > 0, slotLock.lockIfAvailable() else { return }
        guard pending < slots.count, count <= slots[head].samples.count else {
            slotLock.unlock()
            return
        }
        let index = (head + pending) % slots.count
        slots[index].count = count
        slots[index].start = when.isHostTimeValid
            ? AVAudioTime.seconds(forHostTime: when.hostTime)
            : Self.now - Double(count) / sampleRate
        slots[index].samples.withUnsafeMutableBufferPointer { destination in
            if stride == 1 {
                destination.baseAddress!.update(from: channel, count: count)
            } else {
                for i in 0..<count { destination[i] = channel[i * stride] }
            }
        }
        pending += 1
        slotLock.unlock()
        wake.add(data: 1) // Dispatch coalesces wakeups.
    }

    private func takeChunk() -> Bool {
        slotLock.lock()
        defer { slotLock.unlock() }
        guard pending > 0 else { return false }
        swap(&scratch, &slots[head])
        head = (head + 1) % slots.count
        pending -= 1
        return true
    }

    private func drain() {
        while takeChunk() {
            analyzer.process(scratch.samples, count: scratch.count, start: scratch.start) { frame in
                results.withLock { frames in
                    // Discard stale analysis if the UI is blocked for over a second.
                    if frames.count >= 128 { frames.removeAll(keepingCapacity: true) }
                    frames.append(frame)
                }
            }
        }
    }

    func takeFrames() -> [DetectorFrame] {
        results.withLock { frames in
            let batch = frames
            frames = []
            return batch
        }
    }
}

/// Stream into overlapping windows near 22 ms at the actual route's sample rate.
/// Fifty percent overlap keeps short clicks near a window boundary visible.
private final class SpectrumAnalyzer {
    private let sampleRate: Double
    private let size: Int
    private let exponent: vDSP_Length
    private let fft: FFTSetup
    private var window: [Float]
    private var input: [Float]
    private var work: [Float]
    private var real: [Float]
    private var imaginary: [Float]
    private var power: [Float]
    private var filled = 0
    private var expectedStart: TimeInterval?

    init(sampleRate: Double) throws {
        self.sampleRate = sampleRate
        let logSize = max(7, Int(log2(sampleRate * 0.022).rounded()))
        let length = 1 << logSize
        size = length
        exponent = vDSP_Length(logSize)
        guard let setup = vDSP_create_fftsetup(exponent, FFTRadix(kFFTRadix2)) else {
            throw DetectorError.analyzerUnavailable
        }
        fft = setup
        window = [Float](repeating: 0, count: length)
        input = [Float](repeating: 0, count: length)
        work = [Float](repeating: 0, count: length)
        real = [Float](repeating: 0, count: length / 2)
        imaginary = [Float](repeating: 0, count: length / 2)
        power = [Float](repeating: 0, count: length / 2)
        vDSP_hann_window(&window, vDSP_Length(length), Int32(vDSP_HANN_NORM))
    }

    deinit { vDSP_destroy_fftsetup(fft) }

    func process(_ samples: [Float], count: Int, start: TimeInterval, emit: (DetectorFrame) -> Void) {
        if let expectedStart, abs(start - expectedStart) > 0.01 { filled = 0 }
        expectedStart = start + Double(count) / sampleRate
        var offset = 0
        while offset < count {
            let copied = min(size - filled, count - offset)
            samples.withUnsafeBufferPointer { source in
                input.withUnsafeMutableBufferPointer { target in
                    (target.baseAddress! + filled).update(from: source.baseAddress! + offset, count: copied)
                }
            }
            offset += copied
            filled += copied
            if filled == size {
                let time = start + Double(offset) / sampleRate
                var rms: Float = 0
                vDSP_rmsqv(input, 1, &rms, vDSP_Length(size))
                let db = 20 * log10(max(0.00001, Double(rms)))
                let hz = db > -95 ? peakFrequency() : 0
                emit(DetectorFrame(time: time, db: db, hz: hz))
                filled = size / 2
                input.withUnsafeMutableBufferPointer { buffer in
                    buffer.baseAddress!.update(from: buffer.baseAddress! + filled, count: filled)
                }
            }
        }
    }

    private func peakFrequency() -> Double {
        let half = vDSP_Length(size / 2)
        vDSP_vmul(input, 1, window, 1, &work, 1, vDSP_Length(size))
        work.withUnsafeBufferPointer { samples in
            samples.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: size / 2) { packed in
                real.withUnsafeMutableBufferPointer { r in
                    imaginary.withUnsafeMutableBufferPointer { i in
                        var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                        vDSP_ctoz(packed, 2, &split, 1, half)
                        vDSP_fft_zrip(fft, &split, 1, exponent, FFTDirection(kFFTDirection_Forward))
                        vDSP_zvmags(&split, 1, &power, 1, half)
                    }
                }
            }
        }
        power[0] = 0 // Real FFT packs DC and Nyquist together.
        var maximum: Float = 0
        var bin: vDSP_Length = 0
        vDSP_maxvi(power, 1, &maximum, &bin, half)
        guard maximum > 0 else { return 0 }

        // Refine the peak for bands narrower than one FFT bin.
        let k = Int(bin)
        var offset = 0.0
        if k > 0 && k + 1 < power.count {
            let left = Double(power[k - 1])
            let right = Double(power[k + 1])
            let curvature = left - 2 * Double(maximum) + right
            if curvature < 0 { offset = 0.5 * (left - right) / curvature }
        }
        return (Double(k) + offset) * sampleRate / Double(size)
    }
}
