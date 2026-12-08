//! Nested places: each is assigned from the inside out (SPEC.md 2.8).

type Cell = { value: Int, label: String }

type Board = { cells: List[Cell], rows: List[List[Int]], name: String }

fn set_grid(mut grid: List[List[Int]], row, column, value: Int) {
  grid[row][column] = value
  ()
}

fn relabel(mut cells: List[Cell], index: Int, label: String) {
  cells[index].label = label
  ()
}

fn bump(mut board: Board, index: Int) {
  board.cells[index].value += 1
  board.rows[0][index] = 2
  board.name = "bumped"
}

fn deep(mut boards: List[Board]) {
  boards[0].cells[1].value = 3
  ()
}
