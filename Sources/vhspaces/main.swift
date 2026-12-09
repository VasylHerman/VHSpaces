import Foundation
import VHSpacesCore

// The `vhspaces` command line client: sends a command to the running app over the Unix socket
// and prints the answer. JSON answers are printed indented with sorted keys, ready for `jq`.
//
// Exit codes: 0 ok, 1 the app refused the command, 64 usage error (including an unknown command
// or bad arguments), 69 the app is not running (or quit during `subscribe`),
// 74 any other communication error.

func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data("vhspaces: \(message)\n".utf8))
    exit(code)
}

func printHelp() {
    let width = (CommandSpec.all.map(\.usage.count).max() ?? 0) + 2
    let commands = CommandSpec.all.map { spec in
        let planned = spec.plannedIn.map { " (planned: #\($0))" } ?? ""
        return "  " + spec.usage.padding(toLength: width, withPad: " ", startingAt: 0)
            + spec.summary.en
            .replacing("**", with: "").replacing("`", with: "") + planned
    }
    let option = { (name: String) in "  " + name.padding(toLength: width, withPad: " ", startingAt: 0) }
    print(
        """
        usage: vhspaces <command> [args]

        Commands (sent to the running VHSpaces app):
        \(commands.joined(separator: "\n"))

        Options:
        \(option("--version"))Print the version of this CLI
        \(option("--help"))Show this help

        Docs: https://vasylherman.github.io/VHSpaces/reference/commands/
        """
    )
}

let arguments = Array(CommandLine.arguments.dropFirst())

switch arguments.first {
case "--version", "-v", "version":
    print(VHSpacesInfo.versionLine)
case nil, "--help", "-h", "help":
    printHelp()
case let command?:
    if command.hasPrefix("-") {
        fail("unknown option '\(command)'; run `vhspaces --help`", code: 64)
    }
    // Check the command here first: a typo gets its hint even when the app is not running.
    let parsed: Command
    do throws(CommandError) {
        parsed = try Command.parse(words: arguments)
    } catch {
        fail(error.description, code: 64)
    }
    if case .subscribe = parsed {
        // Each event as it comes: a status bar reads this through a pipe.
        setvbuf(stdout, nil, _IOLBF, 0)
        do {
            try IPCClient.subscribe(IPCRequest(parsed)) { event in print(event.line) }
        } catch .notRunning(let path) {
            fail("VHSpaces is not running (nothing listens on \(path))", code: 69)
        } catch .refused(let reason) {
            fail(reason, code: 1)
        } catch {
            fail(error.description, code: 74)
        }
        fail("VHSpaces quit", code: 69)
    }
    let response: IPCResponse
    do {
        response = try IPCClient.send(IPCRequest(parsed))
    } catch .notRunning(let path) {
        fail("VHSpaces is not running (nothing listens on \(path))", code: 69)
    } catch {
        fail(error.description, code: 74)
    }
    guard response.ok else {
        fail(response.error ?? "the command failed", code: 1)
    }
    switch response.result {
    case nil, .null?:
        break
    case .string(let text)?:
        print(text)
    case let result?:
        print(result.prettyPrinted)
    }
}
