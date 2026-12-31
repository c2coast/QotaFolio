// What Claude reads of the plugin: its two tools, by name, with their descriptions and the input of `usage`, and the
// sentence that the Agent tool's description ends with. register.ts gives them to Claude Code.

export const SENTENCE =
  "Before a large launch, a workflow or about ten agents or more, pass its plan to the `usage` tool, each group's count, model and effort: it projects the share of each Claude account's week the plan takes, from this person's own record of work."

export const DESCRIPTION =
  "Shows how much usage each of the user's AI accounts has left, from the QotaFolio app. Given `agents`, a " +
  "launch you are planning, it projects the share of each Claude account's week that the launch takes, from what the " +
  "user's own agents have cost, and says whether it fits in what is left. One call answers one launch, so a " +
  'second call with a lighter launch compares the two. It is useful before work that spends a lot, and when ' +
  'the user asks which account has room.'

/** The usage tool's input: a launch, in the groups that Kit's `FanOut` reads, kit/engine/fit/FanOut.swift. */
export const USAGE_INPUT = {
  type: 'object',
  properties: {
    agents: {
      type: 'array',
      description:
        'The launch to project: one group for each model and effort, counting the agents that those agents launch ' +
        'too. Leave it out to read what each account has left.',
      items: {
        type: 'object',
        properties: {
          count: { type: 'integer', minimum: 1, description: 'How many agents are in the group.' },
          model: { type: 'string', enum: ['fable', 'opus', 'sonnet', 'haiku'], description: 'The model they run on.' },
          effort: { type: 'string', enum: ['low', 'medium', 'high', 'xhigh', 'max'], description: 'The effort they run at.' },
          minutes: {
            type: 'integer',
            minimum: 1,
            description:
              "How long each is expected to run. Give it only when somebody named a length: without it the figure stands on the user's usual agents.",
          },
        },
        required: ['count', 'model', 'effort'],
      },
    },
  },
}

export const ROOM_DESCRIPTION =
  'Shows every agent of this session that has not ended, its own agents and theirs too, with each one’s model, ' +
  'effort, how full its context is and what it is doing now; give an agent’s number or name to read its latest ' +
  'lines. Read it before you ask the user what your agents are doing, and before ' +
  'you wait on one, because the agents you launched cannot tell you while they work and this can.'

export const TOOL = 'mcp__qotafolio__usage'
export const ROOM_TOOL = 'mcp__qotafolio__room'
