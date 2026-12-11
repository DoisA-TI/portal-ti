'use client';

import * as React from 'react';
import { usePathname, useRouter } from 'next/navigation';
import { canOpenRoute, useAuth } from '@/contexts/auth-context';

/**
 * Protege as rotas do grupo (dashboard). Como o token vive no localStorage
 * (sem cookie/sessão de servidor), a checagem só é possível no cliente —
 * por isso este componente é 'use client' e redireciona via useEffect em vez
 * de bloquear no middleware do Next.
 */
export function RequireAuth({ children }: { children: React.ReactNode }) {
  const { user, loading } = useAuth();
  const router = useRouter();
  const pathname = usePathname();
  const allowed = canOpenRoute(user, pathname);

  React.useEffect(() => {
    if (!loading && !user) {
      router.replace('/login');
    } else if (!loading && !allowed) {
      // TI de obra caiu numa tela da Matriz (link antigo/favorito).
      router.replace('/dashboard');
    }
  }, [loading, user, allowed, router]);

  if (loading) {
    return <div className="flex min-h-screen items-center justify-center text-sm text-muted-foreground">Carregando...</div>;
  }

  if (!user || !allowed) return null;

  return <>{children}</>;
}
