"""Start the IDE:  python -m fpga_ide [project-folder]   (run from ide/)"""
import os
import sys
from pathlib import Path

from PySide6.QtGui import QIcon
from PySide6.QtWidgets import QApplication

from .mainwindow import MainWindow


def main():
    # An app started from Finder or the Dock gets a minimal PATH; make sure
    # Nix (for the toolchain shell) can still be found.
    extra = [str(Path.home() / ".nix-profile/bin"), "/nix/var/nix/profiles/default/bin",
             "/run/current-system/sw/bin", "/opt/homebrew/bin", "/usr/local/bin"]
    path = os.environ.get("PATH", "").split(os.pathsep)
    os.environ["PATH"] = os.pathsep.join(path + [p for p in extra if p not in path and os.path.isdir(p)])

    app = QApplication(sys.argv)
    app.setApplicationName("FPGA Workbench")
    # Window icon, and the Dock icon on macOS while the IDE runs.
    app.setWindowIcon(QIcon(str(Path(__file__).parent / "icons" / "app.png")))
    project = Path(sys.argv[1]) if len(sys.argv) > 1 else None
    w = MainWindow(project)
    w.show()
    sys.exit(app.exec())


if __name__ == "__main__":
    main()
