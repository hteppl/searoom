import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())
if let command = Command(arguments) {
    exit(command.run())
}
runApp(showWindow: !arguments.contains("--hidden"))
