import unittest
from next_number import next_number
from select_simulator import choose

def device(name, udid, available=True, state="Shutdown"):
    return dict(name=name, udid=udid, isAvailable=available, state=state)

class BuildTests(unittest.TestCase):
    def test_first_upload(self):
        self.assertEqual(next_number(""), 1)

    def test_increment(self):
        self.assertEqual(next_number(" 49\n"), 50)

    def test_unexpected_response(self):
        for result in ("error", "1.3", "-8"):
            with self.assertRaises(ValueError):
                next_number(result)

    def test_latest_available_iphone(self):
        self.assertEqual(choose({
            "runtime.iOS-18-6": [device("iPhone 16","old")],
            "runtime.iOS-26-1": [device("iPad Pro","pad"),device("iPhone 17","new")],
            "runtime.iOS-26-2": [device("iPhone 17","gone",False)],
        }), "new")

    def test_prefer_booted(self):
        self.assertEqual(choose({"runtime.iOS-26-1": [
            device("iPhone 17","a",state="Booted"),device("iPhone 16","b")]}), "a")

    def test_no_supported_runtime(self):
        with self.assertRaises(ValueError):
            choose({"runtime.iOS-16-2":[device("iPhone 14","old")]})

if __name__ == "__main__":
    unittest.main()
