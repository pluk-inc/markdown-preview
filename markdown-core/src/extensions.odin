// The extensions that are built into the core: the one place that names
// them. The core knows each only through the contract (`extension`).
// An extension that is built in is one line here.
package mdcore

import mermaid "../extensions/mermaid"
import syntax "../extensions/syntax"
import "extension"

// The block extensions: fenced code blocks that show as figures.
@(private)
block_extensions: [1]extension.Block

// The color extensions: the colors of the code of a code block.
@(private)
color_extensions: [1]extension.Colors

// When the runtime starts (`mdcore_create`, one time for the process).
@(init, private)
use_extensions :: proc "contextless" () {
	block_extensions = {mermaid.BLOCK}
	extension.use(block_extensions[:])
	color_extensions = {syntax.COLORS}
	extension.use_colors(color_extensions[:])
}
