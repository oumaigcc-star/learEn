"""Locate the real Swift package modules for the legacy command-line model checks."""
from pathlib import Path
import os
import subprocess

def link_flags():
    root = Path(os.environ.get('ENAPP_TOOLKIT_ROOT', '/tmp/enapp-toolkit-native'))
    binary = root / 'debug'
    if not (binary / 'libLearningToolkitHost.dylib').exists():
        package = Path(__file__).parents[1] / 'Packages/LearningToolkit'
        subprocess.run(['swift', 'build', '--build-system', 'native', '--package-path', str(package), '--scratch-path', str(root), '--product', 'LearningToolkitHost', '-j', '4'], check=True)
    include = [binary / 'Modules',
        root / 'checkouts/swift-numerics/Sources/_NumericsShims/include',
        root / 'checkouts/swift-cmark/src/include',
        root / 'checkouts/swift-cmark/extensions/include',
        root / 'checkouts/swift-markdown/Sources/CAtomic/include']
    flags = []
    for folder in include:
        flags.extend(['-I', str(folder)])
    return flags + ['-L', str(binary), '-lLearningToolkitHost', '-Xlinker', '-rpath', '-Xlinker', str(binary)]
