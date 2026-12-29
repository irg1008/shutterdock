import EditKit
import Testing

@Suite struct MagnetTests {
    @Test(arguments: [(-1.0...1.0, 0.0), (-180...180, 0), (0...1, 0.5), (0...1, 1), (0...1, 0)] as [(ClosedRange<Double>, Double)])
    func holdsTheUsualValueAndReachesAllOthers(range: ClosedRange<Double>, usual: Double) {
        let magnet = Magnet(range: range, usual: usual)
        let width = range.upperBound - range.lowerBound
        #expect(abs(magnet.value(at: range.lowerBound) - range.lowerBound) < 0.0001)
        #expect(abs(magnet.value(at: range.upperBound) - range.upperBound) < 0.0001)
        for near in [-0.025, 0, 0.025] where range.contains(usual + near * width) { #expect(magnet.value(at: usual + near * width) == usual) }
        var last = range.lowerBound
        for step in 0...200 {
            let value = range.lowerBound + width * Double(step) / 200
            let back = magnet.value(at: magnet.place(of: value))
            #expect(abs(back - value) < 0.0001 * width)
            #expect(back >= last - 0.0001 * width)
            last = back
        }
    }
}
