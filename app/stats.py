"""Small calculations the toy app shows on its page."""


def average(values):
    """Return the arithmetic mean of a list of numbers, or 0.0 for an empty list."""
    if not values:
        return 0.0
    return sum(values) / len(values)


def median(values):
    """Return the middle value of a list of numbers, or 0.0 for an empty list."""
    if not values:
        return 0.0
    middle = len(values) // 2
    return values[middle]
