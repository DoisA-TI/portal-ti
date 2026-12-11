import { Controller, Get, UseGuards } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { DepartmentsService } from './departments.service';
import { JwtAuthGuard } from '../../common/guards/jwt-auth.guard';
import { RolesGuard } from '../../common/guards/roles.guard';
import { AllowObraRestricted } from '../../common/auth/obra-scope';

@ApiTags('Departamentos')
@ApiBearerAuth()
@UseGuards(JwtAuthGuard, RolesGuard)
@AllowObraRestricted() // lista para os formulários de entrega
@Controller('departments')
export class DepartmentsController {
  constructor(private readonly departmentsService: DepartmentsService) {}

  @Get()
  @ApiOperation({ summary: 'Lista departamentos (para dropdowns de alocação/rateio)' })
  findAll() {
    return this.departmentsService.findAll();
  }
}
