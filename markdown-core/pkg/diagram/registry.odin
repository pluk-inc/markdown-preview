// Port of src/diagrams/registry.ts and src/index.ts.
package diagram

import agentflow "diagrams/agentflow"
import architecture "diagrams/architecture"
import block "diagrams/block"
import c4 "diagrams/c4"
import class "diagrams/class"
import cynefin "diagrams/cynefin"
import er "diagrams/er"
import eventmodeling "diagrams/eventmodeling"
import flowchart "diagrams/flowchart"
import gantt "diagrams/gantt"
import git "diagrams/git"
import info "diagrams/info"
import ishikawa "diagrams/ishikawa"
import journey "diagrams/journey"
import kanban "diagrams/kanban"
import mindmap "diagrams/mindmap"
import packet "diagrams/packet"
import pie "diagrams/pie"
import quadrant "diagrams/quadrant"
import radar "diagrams/radar"
import railroad "diagrams/railroad"
import requirement "diagrams/requirement"
import sankey "diagrams/sankey"
import sequence "diagrams/sequence"
import state "diagrams/state"
import swimlane "diagrams/swimlane"
import timeline "diagrams/timeline"
import treemap "diagrams/treemap"
import treeview "diagrams/treeview"
import usecase "diagrams/usecase"
import venn "diagrams/venn"
import wardley "diagrams/wardley"
import xychart "diagrams/xychart"

// Every implemented diagram type. The upstream generates its list; the port adds each type
// here once all of its oracle cases are equal.
ALL := [?]Diagram{flowchart.FLOWCHART, sequence.SEQUENCE, class.CLASS, state.STATE, er.ER, requirement.REQUIREMENT, mindmap.MINDMAP, kanban.KANBAN, architecture.ARCHITECTURE, block.BLOCK, c4.C4, swimlane.SWIMLANE, usecase.USECASE, agentflow.AGENTFLOW, pie.PIE, radar.RADAR, journey.JOURNEY, timeline.TIMELINE, quadrant.QUADRANT_CHART, xychart.XYCHART, git.GIT_GRAPH, sankey.SANKEY, gantt.GANTT, wardley.WARDLEY, info.INFO, railroad.RAILROAD, eventmodeling.EVENTMODELING, treemap.TREEMAP, cynefin.CYNEFIN, treeview.TREE_VIEW, ishikawa.ISHIKAWA, venn.VENN, packet.PACKET}

// What the upstream's full entry point does when it is imported: `register(...all)`.
register_all :: proc() {
	register(..ALL[:])
}
