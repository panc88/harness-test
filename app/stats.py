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
    ordered = sorted(values)
    middle = len(ordered) // 2
    if len(ordered) % 2:
        return ordered[middle]
    return (ordered[middle - 1] + ordered[middle]) / 2


def spread(values):
    """Return the largest value minus the smallest, or 0.0 for an empty list.

    The list may be in any order.
    """
    if not values:
        return 0.0
    return max(values) - min(values)


def smallest(values):
    """Return the smallest value of a list of numbers, or 0.0 for an empty list.

    The list may be in any order.
    """
    if not values:
        return 0.0
    return min(values)
