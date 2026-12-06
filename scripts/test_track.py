import unittest
from track import MAX_HISTORY, parse_page, record

CODE = "Ab12Cd34"
JOIN = "To join the Example beta, open the link on your iPhone."
LINK = f'<a class="button" href="itms-beta://testflight.apple.com/join/{CODE}">View in TestFlight</a>'


def page(text, link=LINK):
    return f'''<section class="section-header"><div class="beta-status">
      <div class="app-icon"></div><span>{text}</span></div>{link}</section>
      <section><span>This beta is full.</span></section>'''


class TrackerTests(unittest.TestCase):
    def test_only_known_statuses_inside_header(self):
        for source, expected in [
            (page(JOIN), "open"), (page("This beta is full."), "full"),
            (page("This beta isn&#39;t accepting any new testers."), "closed"),
            (page(JOIN, ""), None), (page("Unknown response"), None),
            (page(JOIN, LINK.replace(CODE, CODE.lower())), None),
            ("<span>This beta is full.</span>", None),
        ]:
            with self.subTest(expected=expected):
                self.assertEqual(parse_page(source, CODE), expected)

    def test_preserve_last_known_on_failure(self):
        first = record(None, "open", "2026-12-01T10:00:00Z")
        self.assertIs(record(first, None, "2026-12-01T10:30:00Z"), first)

    def test_change_only_and_last_dates(self):
        times = [f"2026-12-01T{hour:02}:00:00Z" for hour in range(10, 15)]
        row = None
        for status, timestamp in zip(["open", "open", "full", "closed", "closed"], times):
            row = record(row, status, timestamp)
        self.assertEqual(row["checkedAt"], times[-1])
        self.assertEqual(row["lastOpenAt"], times[1])
        self.assertEqual(row["lastNotOpenAt"], times[4])
        self.assertEqual(row["lastFullAt"], times[2])
        self.assertEqual(row["lastClosedAt"], times[4])
        self.assertEqual(row["history"], [
            {"status": "closed", "observedAt": times[3], "previousCheckedAt": times[2]},
            {"status": "full", "observedAt": times[2], "previousCheckedAt": times[1]},
            {"status": "open", "observedAt": times[0]},
        ])

    def test_history_is_bounded(self):
        row = None
        for ix in range(100):
            row = record(row, "open" if ix % 2 == 0 else "closed", str(ix))
        self.assertEqual(len(row["history"]), MAX_HISTORY)
        self.assertEqual(row["history"][0]["observedAt"], "99")


if __name__ == "__main__":
    unittest.main()
