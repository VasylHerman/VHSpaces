import Foundation
import VHSpacesCore

// The `vhspaces` command line client: sends a command to the running app over the Unix socket
// and prints the answer. JSON answers are printed indented with sorted keys, ready for `jq`.
//
// Exit codes: 0 ok, 1 the app refused the command, 64 usage error, 69 the app is not running,
// 74 any other communication error.

func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data("vhspaces: \(message)\n".utf8))
    exit(code)
}

func printHelp() {
    let width = (CLICommand.all.map(\.usage.count).max() ?? 0) + 2
    let commands = CLICommand.all.map { command in
        "  " + command.usage.padding(toLength: width, withPad: " ", startingAt: 0) + command.summary
    }
    print(
        """
        usage: vhspaces <command> [args]

        Commands (sent to the running VHSpaces app):
        \(commands.joined(separator: "\n"))

        Options:
          \("--version".padding(toLength: width, withPad: " ", startingAt: 0))Print the version of this CLI
          \("--help".padding(toLength: width, withPad: " ", startingAt: 0))Show this help

        Docs: https://vasylherman.github.io/VHSpaces/reference/cli/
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
    let response: IPCResponse
    do {
        response = try IPCClient.send(IPCRequest(command: command, args: Array(arguments.dropFirst())))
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
