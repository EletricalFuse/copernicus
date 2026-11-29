import request from 'supertest';
import { BridgeService } from '../bridge-service';
import { RobloxStudioTools } from '../tools';
import { createHttpServer } from '../http-server';

test('benchmark start returns a job promptly and status returns the engine report separately', async () => {
  const bridge = new BridgeService();
  const send = jest.spyOn(bridge, 'sendRequest');
  send.mockResolvedValueOnce({state:'running',jobId:'test-job'})
    .mockResolvedValueOnce({state:'completed',jobId:'test-job',result:{success:true,phases:[{mode:'Live',maxMs:45}]}});
  const app = createHttpServer(new RobloxStudioTools(bridge), bridge);
  const started = await request(app).post('/mcp/start_foliage_benchmark').send({density:8}).expect(200);
  expect(send).toHaveBeenNthCalledWith(1, '/api/start-foliage-benchmark', {density:8});
  expect(JSON.parse(started.body.content[0].text)).toEqual({state:'running',jobId:'test-job'});
  const result = await request(app).post('/mcp/get_foliage_benchmark').send({}).expect(200);
  expect(send).toHaveBeenNthCalledWith(2, '/api/get-foliage-benchmark', {});
  expect(JSON.parse(result.body.content[0].text).result.phases[0].maxMs).toBe(45);
});
