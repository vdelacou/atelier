import { db } from '@/src/db';

export const GET = async (_request: Request, { params }: { params: Promise<{ id: string }> }) => {
  const { id } = await params;
  return Response.json(await db.query(`select * from orders where id = '${id}'`));
};
