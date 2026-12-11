'use client';

import * as React from 'react';
import { apiFetch, getToken, setToken } from '@/lib/api-client';

export interface AuthUser {
  id: string;
  name: string;
  email: string;
  role: 'ADMIN' | 'FINANCEIRO' | 'SUPORTE';
  /** false = só enxerga as obras em `obras` (TI de obra). ADMIN sempre vê tudo. */
  allObras?: boolean;
  obras?: { id: string; name: string }[];
}

/** TI de obra: vê e opera só as obras liberadas no cadastro dele. */
export function isObraRestricted(user: AuthUser | null | undefined): boolean {
  return !!user && user.role !== 'ADMIN' && user.allObras === false;
}

/**
 * Telas que o TI de obra pode abrir. O resto (contratos, fornecedores,
 * financeiro, conciliação bancária...) é da Matriz — o backend também barra.
 */
export const OBRA_RESTRICTED_ROUTES = [
  '/dashboard',
  '/ativos',
  '/importar-extrato',
  '/importar-guia-entrega',
  '/relatorios',
  '/configuracoes',
];

export function canOpenRoute(user: AuthUser | null | undefined, pathname: string): boolean {
  if (!isObraRestricted(user)) return true;
  return OBRA_RESTRICTED_ROUTES.some((r) => pathname === r || pathname.startsWith(r + '/'));
}

interface LoginResponse {
  accessToken: string;
  user: AuthUser;
}

interface AuthContextValue {
  user: AuthUser | null;
  /** true = TI de obra (escopo limitado às obras liberadas). */
  restricted: boolean;
  loading: boolean;
  login: (email: string, password: string) => Promise<void>;
  logout: () => void;
}

const AuthContext = React.createContext<AuthContextValue | null>(null);
const USER_KEY = 'itam:user';

/**
 * Contexto de autenticação. Guarda o JWT e os dados do usuário no
 * localStorage (por isso todo consumo é feito em componentes client) — não
 * há sessão de servidor: cada aba do navegador lê o mesmo token gravado.
 */
export function AuthProvider({ children }: { children: React.ReactNode }) {
  const [user, setUser] = React.useState<AuthUser | null>(null);
  const [loading, setLoading] = React.useState(true);

  React.useEffect(() => {
    const token = getToken();
    const storedUser = localStorage.getItem(USER_KEY);
    if (token && storedUser) {
      try {
        setUser(JSON.parse(storedUser));
      } catch {
        setToken(null);
        localStorage.removeItem(USER_KEY);
      }
      // Recarrega perfil e obras liberadas — a Matriz pode ter mudado o acesso
      // desde o último login. (Se a sessão expirou, o api-client cuida do 401.)
      apiFetch<AuthUser>('/users/me')
        .then((fresh) => {
          localStorage.setItem(USER_KEY, JSON.stringify(fresh));
          setUser(fresh);
        })
        .catch(() => undefined);
    }
    setLoading(false);
  }, []);

  const login = React.useCallback(async (email: string, password: string) => {
    const response = await apiFetch<LoginResponse>('/auth/login', {
      method: 'POST',
      body: JSON.stringify({ email, password }),
    });
    setToken(response.accessToken);
    localStorage.setItem(USER_KEY, JSON.stringify(response.user));
    setUser(response.user);
  }, []);

  const logout = React.useCallback(() => {
    setToken(null);
    localStorage.removeItem(USER_KEY);
    setUser(null);
  }, []);

  const restricted = isObraRestricted(user);
  return (
    <AuthContext.Provider value={{ user, restricted, loading, login, logout }}>{children}</AuthContext.Provider>
  );
}

export function useAuth() {
  const ctx = React.useContext(AuthContext);
  if (!ctx) throw new Error('useAuth precisa ser usado dentro de <AuthProvider>');
  return ctx;
}
