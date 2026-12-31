import Foundation
import Kit
import Testing

/// How wide the range of an estimate is, as its two ends in times the likely figure. The powers of two are worked by hand.
///
/// Usual agents miss by b, from past bodies, and a layout by 0.4 and 2.8 times, 2^−1.3219 and 2^1.4854. The start is the root of the two squares: with no past body
/// b is a half and twice, so a = √(1 + 1.7475) = 1.6576 below, 0.317 times, and c = √(1 + 2.2065) = 1.7907 above, 3.46 times.
@Suite("The range of an estimate")
struct RangeTests {
    static func ends(_ world: EstimateWorld) throws -> ClosedRange<Double> { try world.kept(EstimateWorld.layout(EstimateWorld.builders())).ends }

    static func expect(_ world: EstimateWorld, _ low: Double, _ high: Double, _ place: SourceLocation = #_sourceLocation) throws {
        let ends = try ends(world)
        #expect(abs(ends.lowerBound - low) < 0.002 && abs(ends.upperBound - high) < 0.01, "\(ends)", sourceLocation: place)
    }

    @Test func `with no past and nothing kept`() throws { try Self.expect(.worked(), 0.317, 3.46) }

    /// b is 1 below, and above it is place 17.5 of the twenty over the level: 2^(0.625 + 1). So 2^−√(0 + 1.7475) is 0.4, and 2^√(2.6406 + 2.2065) = 2^2.2016.
    @Test func `with ten past bodies that took a half`() throws { try Self.expect(PastBodiesTests.half, 0.4, 4.6) }

    /// The made-up ten are 1.25, 0.75, 0.5, 0.3 and 0.1 times a and c. Ten kept at 1.5, 2^0.585, put the tenth at place 1.5, between −0.75 a and −0.5 a, 2^−1.036 = 0.488,
    /// and the ninetieth at 17.5, between 0.5 c and 0.75 c, 2^1.119 = 2.17. Ten each at 0.6, 1 and 1.4 put them at 0.6 and 1.43. All four are inside the start,
    /// and the start holds.
    @Test(arguments: [Array(repeating: 1.5, count: 10), (0..<30).map { [0.6, 1, 1.4][$0 % 3] }])
    func `kept estimates that would narrow it do not`(took: [Double]) throws {
        var world = EstimateWorld.worked()
        world.estimates(took)
        try Self.expect(world, 0.317, 3.46)
    }

    /// Ten kept at 6 times, 2^2.585, are above all of the made-up ones, 1.25 c = 2.238, so place 17.5 is one of them. Ten kept at 0.1 are below them all, and so is place 1.5.
    @Test(arguments: [(6.0, 0.317, 6.0), (0.1, 0.1, 3.46)])
    func `kept estimates widen it on the side that they missed on`(took: Double, low: Double, high: Double) throws {
        var world = EstimateWorld.worked()
        world.estimates(Array(repeating: took, count: 10))
        try Self.expect(world, low, high)
    }

    /// The latest hundred alone are kept in mind: ten at 6 times and then a hundred that took what was said.
    @Test func `the latest hundred kept estimates count`() throws {
        var world = EstimateWorld.worked()
        world.estimates(Array(repeating: 6, count: 10) + Array(repeating: 1, count: 100))
        try Self.expect(world, 0.317, 3.46)
        #expect(try world.text(EstimateWorld.layout(EstimateWorld.builders())).contains("Of your latest 100 estimates whose work was said to be over, 100 ended inside their range, none above it and none below, and none under the likely figure."))
    }

    /// Twelve bodies at 1 put b at places 1.7 and 19.3 of 22: 2^∓0.575. So a = √(0.3306 + 1.7475) = 1.4416, 0.368 times, and c = √(0.3306 + 2.2065) = 1.5928, 3.016 times. The
    /// eleven kept put the tenth at place 1.6 of 21, between −1.25 a and −0.75 a, 2^−1.37 = 0.387, and the ninetieth at 18.4, between 0.75 c and 1.25 c, 2^1.513 = 2.85.
    @Test func `with twelve past bodies and eleven kept`() throws {
        var world = EstimateWorld.worked()
        world.usualSonnet()
        for lead in 0..<12 { world.body("l\(lead)", at: -20_000, taking: [1, 1, 1]) }
        world.estimates([0.2, 0.5, 0.6, 0.7, 0.8, 0.9, 1.1, 1.2, 1.3, 1.5, 4])
        try Self.expect(world, 0.368, 3.016)
    }

    @Test(arguments: [(0.2, "below its range, and under"), (0.9, "inside its range, and under"), (1.0, "inside its range, and not under"), (4.0, "above its range, and not under")])
    func `one kept estimate is said by itself`(took: Double, came: String) throws {
        var world = EstimateWorld.worked()
        world.estimates([took])
        #expect(try world.text(EstimateWorld.layout(EstimateWorld.builders())).contains(
            "Your one estimate whose work was said to be over ended \(came) the likely figure. It says nothing of what a session does itself, so the range is no narrower than a fixed start."))
    }
}
