# 9Router Nim Combo Fallback Engine powered by MBVM-DB CSR Graph
# Zero-Alloc, sub-microsecond BFS resolution

import std/[tables, sequtils]
import ../db/csr

type
  ModelGraph* = ref object
    nodeNames*: seq[string]
    nameToId*: Table[string, int32]
    graph*: CSRGraph
    scratch*: ScratchBuffer

proc newModelGraph*(models: seq[string]): ModelGraph =
  result = ModelGraph(
    nodeNames: models,
    nameToId: initTable[string, int32](),
    scratch: initScratch(max(models.len, 1024))
  )
  for i, m in models:
    result.nameToId[m] = int32(i)

proc buildComboGraph*(mg: ModelGraph, combos: seq[(string, seq[string])]) =
  let count = mg.nodeNames.len
  var adj = newSeq[seq[GraphEdge]](count)
  for i in 0 ..< count:
    adj[i] = @[]

  for (comboName, chain) in combos:
    if chain.len > 1:
      for i in 0 ..< chain.len - 1:
        let fromName = chain[i]
        let toName = chain[i + 1]
        if mg.nameToId.hasKey(fromName) and mg.nameToId.hasKey(toName):
          let u = mg.nameToId[fromName]
          let v = mg.nameToId[toName]
          adj[u].add(GraphEdge(target: v, rel: RelFallback))

  mg.graph = initCSRGraph(count, adj)

proc getFallbackSequence*(mg: ModelGraph, startModel: string, maxDepth: int = 5): seq[string] =
  if not mg.nameToId.hasKey(startModel):
    return @[startModel]

  let u = mg.nameToId[startModel]
  let sequenceIds = mg.graph.traverseBFS(u, mg.scratch, maxDepth)
  result = @[]
  for id in sequenceIds:
    if id >= 0 and id < mg.nodeNames.len.int32:
      result.add(mg.nodeNames[id])
