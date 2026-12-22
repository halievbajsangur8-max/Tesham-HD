import re
import sys

def next_number(previous):
    value = previous.strip()
    if not value:
        return 1
    if not re.fullmatch("[0-9]+", value):
        raise ValueError("Expected an integer build number from TestFlight")
    return int(value) + 1

if __name__ == "__main__":
    print(next_number(sys.argv[1]))
