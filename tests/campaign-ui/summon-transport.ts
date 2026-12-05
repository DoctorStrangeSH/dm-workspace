import type { SummonRequest } from '../../src/lib/types'

const handlers = new Map<string, (payload: unknown) => void>()

Object.assign(window, {
  __summonLab: {
    emit(event: string, record: SummonRequest) {
      handlers.get(event)?.({ payload: { record } })
    },
  },
})

export function createClient() {
  const channel = {
    on(_type: string, { event }: { event: string }, handler: (payload: unknown) => void) {
      handlers.set(event, handler)
      return channel
    },
    subscribe() {
      return channel
    },
  }
  return {
    realtime: { setAuth: async () => {} },
    channel: () => channel,
    removeChannel: () => handlers.clear(),
    from: () => ({
      select: () => ({
        eq: (_column: string, id: string) => ({
          maybeSingle: async () => ({
            data: { id, username: 'luna', display_name: 'Луна' },
          }),
        }),
      }),
    }),
  }
}
