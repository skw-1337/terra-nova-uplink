# After a run of the game: does DOSBox's stderr.txt (the game's _DOSBOX folder) hold illegal memory accesses?
#   python tools/illegal_scan.py PATH\stderr.txt
# exit 1 with one paragraph (how many, of which kind, the code addresses, the bursts) when it does, 0 when not,
# 2 when the file cannot be read. Reads that file only (live/illegal_watch.py: scan).
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'live'))
import illegal_watch  # noqa: E402

if __name__ == '__main__':
    sys.exit(illegal_watch.main(sys.argv))
