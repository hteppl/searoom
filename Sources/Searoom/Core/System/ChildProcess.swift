import Foundation

/// A child in its own process group, so that a hung git is stopped together with the ssh it started.
struct ChildProcess {
    private let process: pid_t
    private let input: Int32
    private let output: Int32
    private let errors: Int32

    /// nil if the program could not be started.
    init?(_ program: String, _ arguments: [String], _ variables: [String: String]) {
        guard let pipes = Pipes() else { return nil }
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, pipes.input.read, STDIN_FILENO)
        posix_spawn_file_actions_adddup2(&actions, pipes.output.write, STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, pipes.errors.write, STDERR_FILENO)
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setpgroup(&attributes, 0)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT))

        let argv = ([program] + arguments).map { strdup($0) } + [nil]
        let envp = variables.map { strdup("\($0)=\($1)") } + [nil]
        defer { for text in argv + envp { free(text) } }
        var child: pid_t = 0
        let isStarted = posix_spawn(&child, program, &actions, &attributes, argv, envp) == 0
        pipes.closeChildEnds()
        guard isStarted else {
            pipes.closeOwnEnds()
            return nil
        }
        process = child
        input = pipes.input.write
        output = pipes.output.read
        errors = pipes.errors.read
        for end in [input, output, errors] { _ = fcntl(end, F_SETFL, O_NONBLOCK) }
        _ = fcntl(input, F_SETNOSIGPIPE, 1)
    }

    /// Feeds the input and collects the output until the child ends. nil if it takes longer than `timeout`.
    func finish(input data: [UInt8], timeout: Double) -> Tool.Output? {
        let deadline = Date().addingTimeInterval(timeout)
        var sent = 0
        var isInputOpen = true
        var open: Set = [output, errors]
        var collected: [Int32: Data] = [:]
        var status: Int32?
        var buffer = [UInt8](repeating: 0, count: 65_536)
        defer {
            if isInputOpen { close(input) }
            close(output)
            close(errors)
        }

        while status == nil || !open.isEmpty {
            if status == nil {
                var code: Int32 = 0
                if waitpid(process, &code, WNOHANG) == process { status = code }
            }
            if isInputOpen && (sent == data.count || status != nil) {
                close(input)
                isInputOpen = false
            }
            var waiting = open.map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
            if isInputOpen { waiting.append(pollfd(fd: input, events: Int16(POLLOUT), revents: 0)) }
            // Once the tool itself is gone, take what is left and do not wait for helpers it left running.
            let ready = poll(&waiting, nfds_t(waiting.count), status == nil ? 20 : 0)
            if status != nil && ready == 0 { break }
            for item in waiting where item.revents != 0 {
                if item.fd == input {
                    let written = data[sent...].withUnsafeBytes { write(input, $0.baseAddress, $0.count) }
                    if written > 0 { sent += written } else if errno != EAGAIN { sent = data.count }
                } else {
                    let count = read(item.fd, &buffer, buffer.count)
                    if count > 0 { collected[item.fd, default: Data()].append(contentsOf: buffer[..<count]) }
                    if count == 0 || (count < 0 && errno != EAGAIN && errno != EINTR) { open.remove(item.fd) }
                }
            }
            if status == nil && Date() > deadline {
                kill(-process, SIGKILL)
                waitpid(process, nil, 0)
                return nil
            }
        }
        return Tool.Output(
            status: Self.exitCode(status ?? 0),
            bytes: collected[output] ?? Data(),
            errors: collected[errors] ?? Data()
        )
    }

    /// The code the tool returned, or 128 and the signal that stopped it, as in a shell.
    private static func exitCode(_ status: Int32) -> Int32 {
        let signal = status & 0x7f
        return signal == 0 ? (status >> 8) & 0xff : 128 + signal
    }
}

/// Both ends of the three pipes between the app and a child.
private struct Pipes {
    let input: (read: Int32, write: Int32)
    let output: (read: Int32, write: Int32)
    let errors: (read: Int32, write: Int32)

    init?() {
        var ends: [(read: Int32, write: Int32)] = []
        for _ in 0..<3 {
            var pair: [Int32] = [0, 0]
            guard pipe(&pair) == 0 else {
                for end in ends {
                    close(end.read)
                    close(end.write)
                }
                return nil
            }
            ends.append((pair[0], pair[1]))
        }
        input = ends[0]
        output = ends[1]
        errors = ends[2]
    }

    func closeChildEnds() { for end in [input.read, output.write, errors.write] { close(end) } }
    func closeOwnEnds() { for end in [input.write, output.read, errors.read] { close(end) } }
}
