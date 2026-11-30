"""Runs one external tool at a time (make, the programmer, ...) and streams
its output line by line, without freezing the window."""

from PySide6.QtCore import QObject, QProcess, QProcessEnvironment, Signal


def qenv(env: dict):
    q = QProcessEnvironment()
    for k, v in env.items():
        q.insert(k, v)
    return q


class Runner(QObject):
    line = Signal(str)          # one line of output
    finished = Signal(int)      # exit code (-1 = crashed, stopped or not started)

    def __init__(self, parent=None):
        super().__init__(parent)
        self.proc = None
        self._buf = ""

    def busy(self):
        return self.proc is not None

    def start(self, argv, cwd, env: dict):
        assert not self.busy()
        self._buf = ""
        p = QProcess(self)
        p.setProcessChannelMode(QProcess.ProcessChannelMode.MergedChannels)
        p.setWorkingDirectory(str(cwd))
        p.setProcessEnvironment(qenv(env))
        p.readyReadStandardOutput.connect(self._read)
        p.finished.connect(self._done)
        p.errorOccurred.connect(self._error)
        self.proc = p
        p.start(argv[0], argv[1:])

    def stop(self):
        if self.proc:
            self.proc.terminate()
            if not self.proc.waitForFinished(2000):
                self.proc.kill()

    def _read(self):
        text = self._buf + bytes(self.proc.readAllStandardOutput()).decode("utf-8", "replace")
        *lines, self._buf = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
        for ln in lines:
            self.line.emit(ln)

    def _finish(self, code):
        if self._buf:
            self.line.emit(self._buf)
            self._buf = ""
        p, self.proc = self.proc, None
        p.deleteLater()
        self.finished.emit(code)

    def _done(self, code, status):
        if self.proc is None:
            return
        self._read()
        self._finish(code if status == QProcess.ExitStatus.NormalExit else -1)

    def _error(self, err):
        if err == QProcess.ProcessError.FailedToStart and self.proc is not None:
            self.line.emit(f"error: could not start {self.proc.program()!r} "
                           "(is it installed and on PATH?)")
            self._finish(-1)


class EnvCapture(QObject):
    """Runs a command that prints `env -0` and hands back the dict."""
    done = Signal(object, str)    # (env dict or None, error text)

    def __init__(self, parent=None):
        super().__init__(parent)
        self.proc = None

    def start(self, argv, cwd, env: dict, parse):
        self._parse = parse
        p = QProcess(self)
        p.setWorkingDirectory(str(cwd))
        p.setProcessEnvironment(qenv(env))
        p.finished.connect(self._done)
        p.errorOccurred.connect(self._error)
        self.proc = p
        p.start(argv[0], argv[1:])

    def _done(self, code, status):
        p, self.proc = self.proc, None
        if p is None:
            return
        out = bytes(p.readAllStandardOutput())
        err = bytes(p.readAllStandardError()).decode("utf-8", "replace")
        p.deleteLater()
        if code == 0 and status == QProcess.ExitStatus.NormalExit:
            self.done.emit(self._parse(out), err)
        else:
            self.done.emit(None, err or f"exit code {code}")

    def _error(self, e):
        if e == QProcess.ProcessError.FailedToStart and self.proc is not None:
            prog = self.proc.program()
            self.proc = None
            self.done.emit(None, f"could not start {prog!r}: is Nix installed and on PATH?")
