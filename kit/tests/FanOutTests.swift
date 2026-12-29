import Kit
import Testing

/// The words that name a launch of agents, as the mod or a person gives them to `qota usage`.
@Suite("A launch of agents, in words")
struct FanOutTests {
    static func group(_ count: Int, _ family: FanOut.Family, _ effort: FanOut.Effort, _ minutes: Int? = nil) -> FanOut.Group {
        FanOut.Group(count: count, family: family, effort: effort, minutes: minutes)
    }

    @Test(arguments: [
        (["6", "opus", "high"], [group(6, .opus, .high)]),
        (["6", "opus", "high", "60"], [group(6, .opus, .high, 60)]),
        (["6", "opus", "high", "60", "4", "sonnet", "medium"], [group(6, .opus, .high, 60), group(4, .sonnet, .medium)]),
        (["6", "opus", "high", "4", "sonnet", "medium", "5"], [group(6, .opus, .high), group(4, .sonnet, .medium, 5)]),
        (["1", "fable", "max", "2", "haiku", "low", "3", "opus", "xhigh"], [group(1, .fable, .max), group(2, .haiku, .low), group(3, .opus, .xhigh)]),
        (["6 Opus high 60, 4 Sonnet medium"], [group(6, .opus, .high, 60), group(4, .sonnet, .medium)]),
        (["10000", "haiku", "low", "10000"], [group(10_000, .haiku, .low, 10_000)]),
    ])
    func `words name groups, and a number with a model after it opens the next group`(words: [String], groups: [FanOut.Group]) throws {
        #expect(try FanOut(words: words) == FanOut(groups: groups))
    }

    @Test(arguments: [
        ([], "the words end before a count from 1 to 10000."),
        ([""], "the words end before a count from 1 to 10000."),
        (["opus", "high"], "\"opus\" is not a count from 1 to 10000."),
        (["0", "opus", "high"], "\"0\" is not a count from 1 to 10000."),
        (["10001", "opus", "high"], "\"10001\" is not a count from 1 to 10000."),
        (["99999999999999999999", "opus", "high"], "\"99999999999999999999\" is not a count from 1 to 10000."),
        (["6", "gpt", "high"], "\"gpt\" is not a model."),
        (["6", "opus"], "the words end before an effort."),
        (["6", "opus", "ultra"], "\"ultra\" is not an effort."),
        (["6", "opus", "high", "long"], "\"long\" is not a length in minutes from 1 to 10000."),
        (["6", "opus", "high", "60", "4"], "the words end before a model."),
        (["6", "opus", "high", "4", "claude-opus-5-6", "high"], "\"claude-opus-5-6\" is not a model."),
        (["6", "opus", "high", "60", "0", "opus", "high"], "\"0\" is not a count from 1 to 10000."),
    ])
    func `words that name no launch say what is wrong and what a group is, in one line`(words: [String], wrong: String) {
        let form = " A group of agents is a count, a model (fable, opus, sonnet, haiku), an effort (low, medium, high, xhigh, max)"
            + " and, when a length is known, its minutes, such as 6 opus high 60."
        let said = #expect(throws: FanOut.Unreadable.self) { try FanOut(words: words) }
        #expect(said?.description == wrong + form)
    }
}
