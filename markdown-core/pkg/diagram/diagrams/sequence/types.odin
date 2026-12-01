// Port of src/diagrams/sequence/types.ts.
package diagram_sequence

import shared "../../shared"

// The message kinds, numbered as in Mermaid.
LINETYPE :: enum u8 {
	SOLID                             = 0,
	DOTTED                            = 1,
	NOTE                              = 2,
	SOLID_CROSS                       = 3,
	DOTTED_CROSS                      = 4,
	SOLID_OPEN                        = 5,
	DOTTED_OPEN                       = 6,
	LOOP_START                        = 10,
	LOOP_END                          = 11,
	ALT_START                         = 12,
	ALT_ELSE                          = 13,
	ALT_END                           = 14,
	OPT_START                         = 15,
	OPT_END                           = 16,
	ACTIVE_START                      = 17,
	ACTIVE_END                        = 18,
	PAR_START                         = 19,
	PAR_AND                           = 20,
	PAR_END                           = 21,
	RECT_START                        = 22,
	RECT_END                          = 23,
	SOLID_POINT                       = 24,
	DOTTED_POINT                      = 25,
	AUTONUMBER                        = 26,
	CRITICAL_START                    = 27,
	CRITICAL_OPTION                   = 28,
	CRITICAL_END                      = 29,
	BREAK_START                       = 30,
	BREAK_END                         = 31,
	PAR_OVER_START                    = 32,
	BIDIRECTIONAL_SOLID               = 33,
	BIDIRECTIONAL_DOTTED              = 34,
	SOLID_TOP                         = 41,
	SOLID_BOTTOM                      = 42,
	STICK_TOP                         = 43,
	STICK_BOTTOM                      = 44,
	SOLID_ARROW_TOP_REVERSE           = 45,
	SOLID_ARROW_BOTTOM_REVERSE        = 46,
	STICK_ARROW_TOP_REVERSE           = 47,
	STICK_ARROW_BOTTOM_REVERSE        = 48,
	SOLID_TOP_DOTTED                  = 51,
	SOLID_BOTTOM_DOTTED               = 52,
	STICK_TOP_DOTTED                  = 53,
	STICK_BOTTOM_DOTTED               = 54,
	SOLID_ARROW_TOP_REVERSE_DOTTED    = 55,
	SOLID_ARROW_BOTTOM_REVERSE_DOTTED = 56,
	STICK_ARROW_TOP_REVERSE_DOTTED    = 57,
	STICK_ARROW_BOTTOM_REVERSE_DOTTED = 58,
	CENTRAL_CONNECTION                = 59,
	CENTRAL_CONNECTION_REVERSE        = 60,
	CENTRAL_CONNECTION_DUAL           = 61,
}

PLACEMENT :: enum u8 {
	LEFTOF = 0,
	RIGHTOF = 1,
	OVER = 2,
}

// An optional field the upstream leaves `undefined` is a `Maybe` with no value, or a nil
// pointer.
Seq_Text :: struct {
	text: string,
	wrap: Maybe(bool),
}

Seq_Box_Data :: struct {
	text:  Maybe(string),
	color: string,
	wrap:  Maybe(bool),
}

// A box is shared by the participants in it, and compared by identity: a pointer.
Seq_Box :: struct {
	name:       Maybe(string),
	wrap:       bool,
	fill:       string,
	actor_keys: [dynamic]string,
}

// A `Map<string, unknown>`: the keys in the order they were added, and the values by key.
Seq_Map :: struct {
	keys:   [dynamic]string,
	values: map[string]shared.Yaml_Value,
}

seq_map_set :: proc(m: ^Seq_Map, key: string, value: shared.Yaml_Value) {
	if key not_in m.values {
		append(&m.keys, key)
	}
	m.values[key] = value
}

seq_map_get :: proc(m: ^Seq_Map, key: string) -> (shared.Yaml_Value, bool) {
	value, ok := m.values[key]
	return value, ok
}

Seq_Actor :: struct {
	box:         ^Seq_Box,
	name:        string,
	description: string,
	wrap:        bool,
	prev_actor:  Maybe(string),
	next_actor:  Maybe(string),
	links:       Seq_Map,
	properties:  Seq_Map,
	// The id of the page element named by a `details` statement. The port has no page to read it from.
	details:     Maybe(string),
	type:        string,
}

Seq_Numbering :: struct {
	start:   Maybe(f64),
	step:    Maybe(f64),
	visible: bool,
}

// `string | SeqNumbering`.
Seq_Message_Text :: union {
	string,
	Seq_Numbering,
}

// The upstream's `answer` is set only by `addMessage`, which nothing calls: the port leaves it
// out.
Seq_Message :: struct {
	id:                 string,
	from:               Maybe(string),
	to:                 Maybe(string),
	message:            Seq_Message_Text,
	wrap:               bool,
	type:               Maybe(LINETYPE),
	activate:           Maybe(bool),
	placement:          Maybe(PLACEMENT),
	central_connection: Maybe(int),
}

// `string | string[]`: a note over two participants names both.
Seq_Note_Actor :: union {
	string,
	[2]string,
}

Seq_Note :: struct {
	actor:     Seq_Note_Actor,
	placement: PLACEMENT,
	message:   string,
	wrap:      bool,
}

// The `type` of a statement, which the upstream writes as a string. `else` is a word of Odin:
// it is `else_`.
Seq_Statement_Type :: enum u8 {
	addParticipant,
	createParticipant,
	destroyParticipant,
	addMessage,
	centralConnection,
	centralConnectionReverse,
	activeStart,
	activeEnd,
	addALink,
	addLinks,
	addProperties,
	addDetails,
	addNote,
	sequenceIndex,
	boxStart,
	boxEnd,
	loopStart,
	loopEnd,
	rectStart,
	rectEnd,
	optStart,
	optEnd,
	breakStart,
	breakEnd,
	altStart,
	else_,
	altEnd,
	parStart,
	and,
	parEnd,
	criticalStart,
	option,
	criticalEnd,
}

// One entry of the statement list the parser hands to `apply`, as Mermaid's grammar builds it.
//
// The upstream has a field for the text of each kind of block (`loopText`, `optText`,
// `altText`, `parText`, `criticalText`, `optionText`, `breakText`, `color`); each statement has
// one of them at most, and `apply` reads it by the statement's type: the port keeps it in
// `block_text`. The `loopText` of a `loopEnd`, the `color` of a `rectEnd` and the `optText` of
// an `optEnd` and a `breakEnd` are never read, and the port leaves them out.
Seq_Statement :: struct {
	type:                Seq_Statement_Type,
	actor:               Seq_Note_Actor,
	draw:                Maybe(string),
	description:         Maybe(Seq_Text),
	config:              Maybe(string),
	signal_type:         LINETYPE,
	from:                string,
	to:                  string,
	msg:                 Seq_Text,
	activate:            bool,
	central_connection:  int,
	placement:           PLACEMENT,
	text:                Seq_Text,
	box_data:            Seq_Box_Data,
	box_text:            string,
	block_text:          Maybe(Seq_Text),
	sequence_index:      Maybe(f64),
	sequence_index_step: Maybe(f64),
	sequence_visible:    bool,
}

Seq_Item :: union {
	^Seq_Statement,
	string,
	[dynamic]Seq_Item,
}

// A `Map` keeps the order in which keys were added, and an Odin `map` has none: each map
// has a list beside it in that order, which is what the upstream iterates.
Sequence_Model :: struct {
	actors:              map[string]^Seq_Actor,
	actor_keys:          [dynamic]string,
	created_actors:      map[string]int,
	created_keys:        [dynamic]string,
	destroyed_actors:    map[string]int,
	destroyed_keys:      [dynamic]string,
	boxes:               [dynamic]^Seq_Box,
	messages:            [dynamic]Seq_Message,
	notes:               [dynamic]Seq_Note,
	title:               Maybe(string),
	acc_title:           Maybe(string),
	acc_descr:           Maybe(string),
}
