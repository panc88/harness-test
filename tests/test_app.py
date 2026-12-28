from app import fake_data
from app.stats import average, median, smallest, spread
from app.web import render


def test_average_of_two_numbers():
    assert average([2, 4]) == 3.0


def test_average_of_one_number():
    assert average([5]) == 5.0


def test_average_of_empty_list():
    assert average([]) == 0.0


def test_page_shows_fake_rows_and_average(tmp_path):
    db = tmp_path / "demo.db"
    fake_data.create(db, rows=3)
    page = render(db)
    assert "Expenses (fake data)" in page
    assert "Average:" in page
    assert page.count("<tr>") == 3


def test_median_of_unsorted_odd_count():
    assert median([9, 1, 5]) == 5


def test_median_of_even_count():
    assert median([4, 1, 3, 2]) == 2.5


def test_median_of_empty_list():
    assert median([]) == 0.0


def test_spread():
    assert spread([4, 9, 1]) == 8


def test_spread_of_empty_list():
    assert spread([]) == 0.0


def test_smallest():
    assert smallest([1, 4, 9]) == 1


def test_smallest_of_empty_list():
    assert smallest([]) == 0.0


def test_smallest_of_unsorted_list():
    assert smallest([4, 9, 1]) == 1
