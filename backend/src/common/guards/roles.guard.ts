import { CanActivate, ExecutionContext, ForbiddenException, Injectable } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { UserRole } from '@prisma/client';
import { ROLES_KEY } from '../decorators/roles.decorator';
import { ALLOW_OBRA_RESTRICTED_KEY, AuthUser, isRestricted } from '../auth/obra-scope';

/**
 * Compara o role do usuário autenticado com os roles exigidos via @Roles() e
 * barra o usuário restrito a obras fora das rotas marcadas com
 * @AllowObraRestricted().
 */
@Injectable()
export class RolesGuard implements CanActivate {
  constructor(private reflector: Reflector) {}

  canActivate(context: ExecutionContext): boolean {
    const targets = [context.getHandler(), context.getClass()];
    const { user } = context.switchToHttp().getRequest() as { user?: AuthUser };

    if (isRestricted(user) && !this.reflector.getAllAndOverride<boolean>(ALLOW_OBRA_RESTRICTED_KEY, targets)) {
      throw new ForbiddenException('Seu usuário tem acesso só às obras liberadas — esta área é da Matriz.');
    }

    const requiredRoles = this.reflector.getAllAndOverride<UserRole[]>(ROLES_KEY, targets);
    if (!requiredRoles || requiredRoles.length === 0) return true;
    return requiredRoles.includes(user?.role as UserRole);
  }
}
