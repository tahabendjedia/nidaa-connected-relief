// fetch wrapper: base URL from VITE_API_URL, Bearer token from sessionStorage, 401 → sign-in.
// With VITE_USE_MOCK=1 the same calls are answered by src/api/mock.ts (fake data, no server).

// Includes the backend's /api/v1 prefix.
export const API_URL: string = (import.meta.env.VITE_API_URL as string | undefined) || 'http://localhost:8000/api/v1'
export const USE_MOCK = import.meta.env.VITE_USE_MOCK === '1'

const TOKEN_KEY = 'nidaa.token'

export const tokenStore = {
  get: () => sessionStorage.getItem(TOKEN_KEY),
  set: (t: string) => sessionStorage.setItem(TOKEN_KEY, t),
  clear: () => sessionStorage.removeItem(TOKEN_KEY),
}

export class ApiError extends Error {
  status: number
  detail: unknown
  constructor(status: number, detail: unknown) {
    super(typeof detail === 'string' ? detail : `HTTP ${status}`)
    this.status = status
    this.detail = detail
  }
}

type Method = 'GET' | 'POST' | 'PATCH' | 'DELETE'

let onUnauthorized: () => void = () => {
  if (location.pathname !== '/login') location.assign('/login')
}
export function setUnauthorizedHandler(fn: () => void) {
  onUnauthorized = fn
}

export async function request<T>(method: Method, path: string, body?: unknown): Promise<T> {
  const token = tokenStore.get()
  let status: number
  let data: unknown

  if (USE_MOCK) {
    const { mockFetch } = await import('./mock')
    const res = await mockFetch(method, path, body, token)
    status = res.status
    data = res.body
  } else {
    let res: Response
    try {
      res = await fetch(API_URL + path, {
        method,
        headers: {
          ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}),
          ...(token ? { Authorization: `Bearer ${token}` } : {}),
        },
        body: body !== undefined ? JSON.stringify(body) : undefined,
      })
    } catch {
      throw new ApiError(0, 'network')
    }
    status = res.status
    const text = await res.text()
    data = text ? safeJson(text) : null
  }

  if (status >= 200 && status < 300) return data as T
  const detail = (data as { detail?: unknown } | null)?.detail ?? data
  if (status === 401 && path !== '/auth/login') {
    tokenStore.clear()
    onUnauthorized()
  }
  throw new ApiError(status, detail)
}

function safeJson(text: string): unknown {
  try {
    return JSON.parse(text)
  } catch {
    return text
  }
}

export const api = {
  get: <T>(path: string) => request<T>('GET', path),
  post: <T>(path: string, body?: unknown) => request<T>('POST', path, body ?? {}),
  patch: <T>(path: string, body: unknown) => request<T>('PATCH', path, body),
  del: <T>(path: string) => request<T>('DELETE', path),
}
