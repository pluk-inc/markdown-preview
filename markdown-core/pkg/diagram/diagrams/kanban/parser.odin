// Port of src/diagrams/kanban/parser.ts.
package diagram_kanban

import shared "../../shared"
import common "../common"

tokenize :: proc(src: string) -> common.Outline_Tokens {
	return common.tokenize_outline(src, true)
}

parse_kanban :: proc(src: string, db: common.Outline_Db) -> ^shared.Error {
	return common.parse_outline(src, db, true)
}
