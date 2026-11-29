"""Build a separate local benchmark bridge without replacing the existing plugin."""
from pathlib import Path
ROOT = Path(__file__).resolve().parents[2]
source = (ROOT / 'studio-plugin/plugin.server.luau').read_text(encoding='utf-8')
source = source.replace('http://localhost:3002', 'http://localhost:3003')
source = source.replace('"MCP Integration"', '"Foliage Benchmarks"')
source = source.replace('"MCP Server"', '"Benchmark Bridge"')
source = source.replace('"MCPServerInterface"', '"EarthBenchmarkBridgeInterface"')
source = source.replace('screenGui.Title = "MCP Server v"', 'screenGui.Title = "Foliage Benchmark Bridge v"')
source += '\nif game:GetService("StudioTestService").EditModeActive then activatePlugin() end\n'
source = source.replace(']]>', ']]]]><![CDATA[>')
output = ROOT / 'studio-plugin/FoliageBenchmarkBridge.rbxmx'
output.write_text('''<?xml version="1.0" encoding="utf-8"?>
<roblox version="4"><Item class="Script" referent="0"><Properties>
<string name="Name">FoliageBenchmarkBridge</string><token name="RunContext">0</token>
<string name="Source"><![CDATA[''' + source + ''']]></string>
</Properties></Item></roblox>
''', encoding='utf-8')
print(output)
