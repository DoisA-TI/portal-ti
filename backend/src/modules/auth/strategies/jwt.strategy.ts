import { Injectable, UnauthorizedException } from '@nestjs/common';
import { PassportStrategy } from '@nestjs/passport';
import { UserRole } from '@prisma/client';
import { ExtractJwt, Strategy } from 'passport-jwt';
import { PrismaService } from '../../../prisma/prisma.service';
import { AuthUser } from '../../../common/auth/obra-scope';

export interface JwtPayload {
  sub: string;
  email: string;
  role: UserRole;
}

/**
 * Estratégia Passport que valida o Bearer token e popula `request.user`.
 * O token só identifica o usuário: perfil, status e obras liberadas são lidos
 * do banco a cada requisição, para que desativar alguém ou mudar as obras dele
 * valha na hora, sem esperar o token expirar.
 */
@Injectable()
export class JwtStrategy extends PassportStrategy(Strategy, 'jwt') {
  constructor(private readonly prisma: PrismaService) {
    super({
      jwtFromRequest: ExtractJwt.fromAuthHeaderAsBearerToken(),
      ignoreExpiration: false,
      secretOrKey: process.env.JWT_SECRET ?? 'dev-secret-troque-em-producao',
    });
  }

  async validate(payload: JwtPayload): Promise<AuthUser> {
    const user = await this.prisma.user.findUnique({
      where: { id: payload.sub },
      select: { id: true, email: true, role: true, active: true, allObras: true, obras: { select: { id: true } } },
    });
    if (!user || !user.active) throw new UnauthorizedException('Sessão encerrada — faça login novamente.');
    return {
      id: user.id,
      email: user.email,
      role: user.role,
      obraIds: user.role === UserRole.ADMIN || user.allObras ? null : user.obras.map((o) => o.id),
    };
  }
}
