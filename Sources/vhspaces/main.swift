import Foundation
import VHSpacesCore

// Stub CLI. Commands are sent to the running app over IPC in #10.
let arguments = Array(CommandLine.arguments.dropFirst())

switch arguments.first {
case "--version", "-v", "version":
    print(VHSpacesInfo.versionLine)
case nil, "--help", "-h", "help":
    print(
        """
        usage: vhspaces <command> [args]

          --version    print the version
          --help       show this help

        More commands arrive with the IPC server (#10).
        """
    )
default:
    FileHandle.standardError.write(Data("vhspaces: unknown command '\(arguments[0])'\n".utf8))
    exit(64)  // EX_USAGE
}
