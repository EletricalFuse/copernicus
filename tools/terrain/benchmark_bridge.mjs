// Dedicated local bridge: leaves the Codex-managed MCP process untouched.
import { createHttpServer } from '../../dist/http-server.js';
import { RobloxStudioTools } from '../../dist/tools/index.js';
import { BridgeService } from '../../dist/bridge-service.js';
const bridge = new BridgeService();
const app = createHttpServer(new RobloxStudioTools(bridge), bridge);
app.setMCPServerActive(true);
app.listen(3003, '127.0.0.1', () => console.log('Benchmark bridge: http://localhost:3003'));
setInterval(() => bridge.cleanupOldRequests(), 5000);
