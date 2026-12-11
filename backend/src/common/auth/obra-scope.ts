import { ForbiddenException, NotFoundException, SetMetadata } from '@nestjs/common';
import { Prisma, UserRole } from '@prisma/client';

/**
 * Usuário autenticado, como fica em `request.user` (montado pela JwtStrategy a
 * partir do banco a cada requisição — mudança de permissão vale na hora).
 *
 * `obraIds` = obras liberadas para o usuário, ou `null` quando ele enxerga
 * todas (ADMIN, ou "Todas as obras" no cadastro de usuário).
 */
export interface AuthUser {
  id: string;
  email: string;
  role: UserRole;
  obraIds: string[] | null;
}

/** Usuário com acesso limitado a algumas obras (TI de obra). */
export function isRestricted(user?: AuthUser | null): user is AuthUser & { obraIds: string[] } {
  return !!user && user.obraIds !== null;
}

/** A obra está liberada para o usuário? (sem usuário = chamada interna = liberado) */
export function canAccessObra(user: AuthUser | null | undefined, obraId: string | null | undefined): boolean {
  if (!isRestricted(user)) return true;
  return !!obraId && user.obraIds.includes(obraId);
}

/** Barra a operação numa obra não liberada para o usuário. */
export function assertObraAccess(
  user: AuthUser | null | undefined,
  obraId: string | null | undefined,
  message = 'Esta obra não está liberada para o seu usuário.',
) {
  if (!canAccessObra(user, obraId)) throw new ForbiddenException(message);
}

/**
 * Equipamento fora das obras do usuário: responde como "não encontrado" para
 * não revelar o que existe nas outras obras.
 */
export function assertAssetAccess(user: AuthUser | null | undefined, asset: { obraId: string | null }) {
  if (!canAccessObra(user, asset.obraId)) throw new NotFoundException('Ativo não encontrado');
}

/** Filtro de equipamentos pela obra atual — vazio para quem enxerga todas. */
export function assetScopeWhere(user?: AuthUser | null): Prisma.AssetWhereInput {
  return isRestricted(user) ? { obraId: { in: user.obraIds } } : {};
}

/** Filtro de obras liberadas — vazio para quem enxerga todas. */
export function obraScopeWhere(user?: AuthUser | null): Prisma.ObraWhereInput {
  return isRestricted(user) ? { id: { in: user.obraIds } } : {};
}

/**
 * Por padrão, usuário restrito a obras só acessa o que for marcado com
 * `@AllowObraRestricted()` (controller inteiro ou rota). Tudo o mais —
 * financeiro, contratos, cadastros, usuários — fica só para a Matriz.
 */
export const ALLOW_OBRA_RESTRICTED_KEY = 'allowObraRestricted';
export const AllowObraRestricted = () => SetMetadata(ALLOW_OBRA_RESTRICTED_KEY, true);
