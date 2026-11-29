import { ValidationPipe } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import helmet from 'helmet';
import { AppModule } from './app.module';

async function bootstrap() {
  const app = await NestFactory.create(AppModule);

  app.setGlobalPrefix('api'); // antepone /api a todas las rutas

  //cabecera de seguridad para para no dejar datos en caché
  app.use(helmet());
  app.use((_req: unknown, res: { setHeader: (k: string, v: string) => void }, next: () => void) => {
    res.setHeader('Cache-Control', 'no-store, no-cache, must-revalidate, private');
    next(); //usado para evitar el problema de hace unos años de suplantacion de identidad mediante la cache y no puedan acceder mediante ella
  });

  //para el caso de la version web
  // para que no me bloquee la conexion hacia la app el google
  app.enableCors();

  // valida todos los dtos de entrada antes de llegar al controller
  app.useGlobalPipes(
    new ValidationPipe({
      whitelist: true, // elimina campos extra que no existan en el dto
      forbidNonWhitelisted: true, // error 400 para lo no permitido
      transform: true, // convierte tipos automaticamente segun el dto
    }),
  );

  // realiza el cierre ordenado/seguro caundo se cierre el contenedor o se apague el servidor para evitar la corrupción de datos
  app.enableShutdownHooks();

  const port = Number(process.env.PORT ?? 8000);
  await app.listen(port, '0.0.0.0'); // las interfaces (necesario para docker y tailscale)
}
void bootstrap();
