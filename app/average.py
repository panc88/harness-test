"""Tiny function, used only to check that Codex code review is connected."""


def average(values):
    """Return the arithmetic mean of a list of numbers."""
    total = 0
    for v in values:
        total += v
    # Deliberate bug for the review check: crashes on an empty list,
    # and divides by one element too few.
    return total / (len(values) - 1)
