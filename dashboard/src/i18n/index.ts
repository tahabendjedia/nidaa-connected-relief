import ar from './ar.json'

type Dict = { [k: string]: string | Dict }
const dict = ar as unknown as Dict

/** t('board.title'), t('common.km', { n: 2.4 }). Missing keys return the key, so they are easy to spot. */
export function t(key: string, vars?: Record<string, string | number>): string {
  let node: string | Dict | undefined = dict
  for (const part of key.split('.')) node = typeof node === 'object' ? node[part] : undefined
  if (typeof node !== 'string') return key
  return vars ? node.replace(/\{(\w+)\}/g, (_, k: string) => (k in vars ? String(vars[k]) : `{${k}}`)) : node
}
