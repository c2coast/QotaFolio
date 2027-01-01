import Foundation
import JavaScriptCore

/// What the app's store says to the board, handed to it as text because this folder reads no store.
nonisolated struct BoardStore: Sendable {
    /// The person's own record as JSON, in the shape of `board/SHAPES.md`, section 7. Nil where there is none.
    var record: String?
    /// What a launch of agents takes, for the words of `qota usage`. Nil where there is no record.
    var takes: @Sendable ([String]) -> String?

    static let none = BoardStore(record: nil, takes: { _ in nil })
}

/// The drawing board inside `qota`: the JavaScript of `board/`, run by the engine that is part of macOS, so that nobody has
/// to install anything for it.
///
/// The board is one script, `board/board.js`, which `tools/gen` writes from the modules of `board/`. It is a function: given
/// a host and the name of a module, it gives that module. The host is what `BoardHost` makes, and it is all of the Mac that
/// the board can reach. The same names stand in `board/host.mjs`, which the tests run on Node.
///
/// `BoardCommand` is what `qota` calls, and `BoardPlayer` plays a workflow's script, which a stranger may have written.
nonisolated struct Board {
    /// The folder of the app's resources that holds `board.js` and the files that it reads.
    let folder: URL
    var store = BoardStore.none

    /// Why there is no answer, in a sentence for whoever asked.
    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    /// What `qota board <words>` prints, for the call that came on standard input.
    func answer(_ words: [String], call: String) throws -> String {
        try module("board.mjs", host: BoardHost(folder: folder, store: store)).text(of: "board", [words, call])
    }

    /// One module of the board, in an engine of its own. With no host the engine holds the language and nothing else.
    func module(_ name: String, host: BoardHost?) throws -> Module {
        let script = folder.appending(path: "board.js")
        guard let source = BoardHost.text(at: script.path), let context = JSContext(virtualMachine: JSVirtualMachine()) else {
            throw Failure(description: "The board cannot be read at \(script.path). Install QotaFolio again.")
        }
        let given: Any = host?.functions(in: context) ?? NSNull()
        let value = context.evaluateScript(source, withSourceURL: script)?.call(withArguments: [given, name])
        if let error = context.exception { throw Failure(description: "\(error)") }
        guard let value else { throw Failure(description: "The board holds no module \(name).") }
        return Module(context: context, value: value)
    }

    struct Module {
        let context: JSContext
        let value: JSValue

        /// Calls a function of the module, and gives the text that its promise comes to. The engine takes every step that is
        /// ready before a call returns, and the board waits for nothing outside, so the promise is settled by then.
        func text(of name: String, _ arguments: [Any]) throws -> String {
            var answer: Result<String, Failure>?
            let yes: @convention(block) (JSValue) -> Void = { answer = .success("\($0)") }
            let no: @convention(block) (JSValue) -> Void = { error in
                answer = .failure(Failure(description: error.forProperty("message")?.toString() ?? "\(error)"))
            }
            let promise = value.invokeMethod(name, withArguments: arguments)
            if let error = context.exception { throw Failure(description: "\(error)") }
            promise?.invokeMethod("then", withArguments: [yes, no].map { JSValue(object: $0, in: context) as Any })
            guard let answer else { throw Failure(description: "The board waits for something that never comes.") }
            return try answer.get()
        }
    }
}
