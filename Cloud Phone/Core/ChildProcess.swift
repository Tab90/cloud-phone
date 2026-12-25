import Foundation
import Darwin

enum ChildProcessError: LocalizedError {
    case posix(Int32)

    var errorDescription: String? {
        switch self {
        case .posix(let code):
            return "\(String(cString: strerror(code))) (errno \(code))"
        }
    }
}

/// Minimal child-process runner built on `posix_spawn` and pipes, because Foundation's
/// `Process` is not available on iOS. It works inside the iOS Simulator, which is where
/// the cloud phone runs: the spawned Java binary is a macOS executable.
final class ChildProcess {
    private(set) var pid: pid_t = 0
    private(set) var isRunning = false
    private(set) var appliedWorkingDirectory = false
    private var stdinFD: Int32 = -1

    var onOutput: ((Data) -> Void)?
    var onExit: ((Int32) -> Void)?

    func run(executable: URL, arguments: [String], workingDirectory: URL, environmentOverrides: [String: String] = [:]) throws {
        var inPipe: [Int32] = [-1, -1]
        var outPipe: [Int32] = [-1, -1]
        guard pipe(&inPipe) == 0 else { throw ChildProcessError.posix(errno) }
        guard pipe(&outPipe) == 0 else {
            close(inPipe[0]); close(inPipe[1])
            throw ChildProcessError.posix(errno)
        }

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, inPipe[0], STDIN_FILENO)
        posix_spawn_file_actions_adddup2(&actions, outPipe[1], STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, outPipe[1], STDERR_FILENO)
        posix_spawn_file_actions_addclose(&actions, inPipe[0])
        posix_spawn_file_actions_addclose(&actions, inPipe[1])
        posix_spawn_file_actions_addclose(&actions, outPipe[0])
        posix_spawn_file_actions_addclose(&actions, outPipe[1])
        // `posix_spawn_file_actions_addchdir_np` is marked unavailable in the iOS SDK headers,
        // but the Simulator runs against macOS libSystem where the symbol exists, so look it up
        // at runtime instead of calling it directly.
        if let chdirSymbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "posix_spawn_file_actions_addchdir_np") {
            typealias AddChdir = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?) -> Int32
            let addChdir = unsafeBitCast(chdirSymbol, to: AddChdir.self)
            withUnsafeMutablePointer(to: &actions) { pointer in
                workingDirectory.path.withCString { path in
                    appliedWorkingDirectory = addChdir(UnsafeMutableRawPointer(pointer), path) == 0
                }
            }
        }

        let argvStrings = [executable.path] + arguments
        let cArgs: [UnsafeMutablePointer<CChar>?] = argvStrings.map { strdup($0) } + [nil]
        defer { cArgs.forEach { if let pointer = $0 { free(pointer) } } }

        var environment = ProcessInfo.processInfo.environment
        // The iOS Simulator host (and tools running it, like Revyl) inject iOS-simulator
        // libraries into every process through DYLD_* variables. A macOS child process such
        // as the Java runtime aborts in dyld when it tries to load them ("incompatible
        // platform (have 'iOS-simulator', need 'macOS')"), so the child gets a clean set.
        for key in environment.keys where key.hasPrefix("DYLD_") {
            environment.removeValue(forKey: key)
        }
        environment["TERM"] = "dumb"
        for (key, value) in environmentOverrides {
            environment[key] = value
        }
        let envStrings = environment.map { "\($0.key)=\($0.value)" }
        let cEnv: [UnsafeMutablePointer<CChar>?] = envStrings.map { strdup($0) } + [nil]
        defer { cEnv.forEach { if let pointer = $0 { free(pointer) } } }

        var childPid: pid_t = 0
        let result = posix_spawn(&childPid, executable.path, &actions, nil, cArgs, cEnv)
        guard result == 0 else {
            close(inPipe[0]); close(inPipe[1]); close(outPipe[0]); close(outPipe[1])
            throw ChildProcessError.posix(result)
        }

        // Parent keeps the write end of stdin and the read end of stdout/stderr.
        close(inPipe[0])
        close(outPipe[1])
        stdinFD = inPipe[1]
        pid = childPid
        isRunning = true

        let readFD = outPipe[0]
        let processPid = childPid
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var buffer = [UInt8](repeating: 0, count: 64 * 1024)
            while true {
                let count = read(readFD, &buffer, buffer.count)
                if count > 0 {
                    let data = Data(buffer[0..<count])
                    self?.onOutput?(data)
                } else if count < 0 && errno == EINTR {
                    continue
                } else {
                    break
                }
            }
            close(readFD)

            // Wait for the process to exit so every line of output is delivered first.
            var status: Int32 = 0
            let waited = waitpid(processPid, &status, 0)
            let code: Int32
            if waited == processPid {
                if (status & 0x7F) == 0 {
                    code = (status >> 8) & 0xFF
                } else {
                    code = -Int32(status & 0x7F)
                }
            } else {
                code = -1
            }

            DispatchQueue.main.async {
                guard let self else { return }
                self.isRunning = false
                if self.stdinFD >= 0 {
                    close(self.stdinFD)
                    self.stdinFD = -1
                }
                self.onExit?(code)
            }
        }
    }

    func writeLine(_ text: String) {
        guard stdinFD >= 0, let data = (text + "\n").data(using: .utf8) else { return }
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var written = 0
            let total = raw.count
            while written < total {
                let result = write(stdinFD, base.advanced(by: written), total - written)
                if result > 0 {
                    written += result
                } else if result < 0 && errno == EINTR {
                    continue
                } else {
                    break
                }
            }
        }
    }

    func terminate() {
        guard pid > 0 else { return }
        kill(pid, SIGTERM)
    }

    func forceKill() {
        guard pid > 0 else { return }
        kill(pid, SIGKILL)
    }
}
