import assert from 'node:assert/strict'
import { fileURLToPath } from 'node:url'
import { build } from 'esbuild'

const root = fileURLToPath(new URL('../..', import.meta.url))
const external = ['@/lib/supabase/server', '@/lib/queries/access', 'next/cache', './logs']
const bundle = await build({
  absWorkingDir: root,
  stdin: {
    contents: `
      export { longRest, levelUp, rollDeathSave } from './src/lib/actions/characters'
      export { createEmptyCharacterData } from './src/lib/types'
    `,
    resolveDir: root,
  },
  bundle: true,
  platform: 'node',
  format: 'cjs',
  external,
  write: false,
})
const loadActions = new Function('require', 'module', 'exports', 'Math', bundle.outputFiles[0].text)

export function characterActions(client, userId) {
  const effects = []
  const db = {
    auth: { getUser: async () => ({ data: { user: { id: userId } } }) },
    from(table) {
      assert.equal(table, 'characters')
      const filters = {}
      const query = {
        select: () => query,
        eq(column, value) {
          assert.ok(column === 'id' || column === 'campaign_id')
          filters[column] = value
          return query
        },
        async single() {
          assert.ok(filters.id && filters.campaign_id)
          const { rows } = await client.query(
            'SELECT user_id, data_json, name FROM public.characters WHERE id=$1 AND campaign_id=$2',
            [filters.id, filters.campaign_id]
          )
          return { data: rows[0] ?? null }
        },
      }
      return query
    },
    async rpc(name, { p_character_id, p_campaign_id, p_expected, p_next }) {
      assert.equal(name, 'update_character_data_cas')
      try {
        await client.query('SELECT hp_lab.coordinated_character_save($1,$2,$3,$4)', [
          p_character_id,
          p_campaign_id,
          p_expected,
          p_next,
        ])
        return { data: true, error: null }
      } catch (error) {
        if (error.code === '40001') return { data: false, error: null }
        throw error
      }
    },
  }
  const dependencies = {
    '@/lib/supabase/server': { createClient: async () => db },
    '@/lib/queries/access': { getCampaignAccess: async () => ({ isDm: false }) },
    'next/cache': { revalidatePath: () => effects.push('revalidate') },
    './logs': { logEvent: async () => effects.push('log') },
  }
  const bundledModule = { exports: {} }
  loadActions(
    (name) => {
      assert.ok(Object.hasOwn(dependencies, name), `Unexpected app dependency: ${name}`)
      return dependencies[name]
    },
    bundledModule,
    bundledModule.exports,
    Object.assign(Object.create(Math), { random: () => 0.99 })
  )
  return { ...bundledModule.exports, effects }
}
