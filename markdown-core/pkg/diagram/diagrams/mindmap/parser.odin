// Port of src/diagrams/mindmap/parser.ts.
package diagram_mindmap

import shared "../../shared"
import common "../common"

tokenize :: proc(src: string) -> common.Outline_Tokens {
	return common.tokenize_outline(src, false)
}

parse_mindmap :: proc(src: string, db: common.Outline_Db) -> ^shared.Error {
	return common.parse_outline(src, db, false)
}
