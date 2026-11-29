--!strict

export type Point2 = {
	X: number,
	Z: number,
}

export type Point = {
	X: number,
	Y: number,
	Z: number,
}

export type Settings = {
	CompactLogs: boolean,
	FoliageEnabled: boolean,
	FoliageForestPatch: boolean,
	FoliageForestRegion: boolean,
	FoliageFootprintStuds: number,
	VersionedWorlds: boolean,
	WorldRevisionId: string,
	SourceRegionRadiusMeters: number,
	UseWorldHead: boolean,
	Mesher: string,
	TerrainSeed: number,
	Provider: string,
	TileServiceUrl: string,
	TileServiceMode: string,
	TileServiceSecretName: string,
	Latitude: number,
	Longitude: number,
	ElevationProvider: string,
	PreparationTimeoutSeconds: number,
	TileBatchSize: number,
	HttpTimeoutSeconds: number,
	HttpMaxAttempts: number,
	HttpRequestIntervalSeconds: number,
	MaxResponseBytes: number,
	MaxTriangles: number,
	StudsPerMeter: number,
	SampleSpacingMeters: number,
	FlatShading: boolean,
	ChunkSizeMeters: number,
	RegionRadiusMeters: number,
	ElevationExaggeration: number,
	ElevationOriginMeters: number,
	WorldOffsetX: number,
	WorldOffsetY: number,
	WorldOffsetZ: number,
	CollisionDepthMeters: number,
	CollisionFidelity: string,
	RenderMode: string,
	AppearanceMode: string,
	BudgetMilliseconds: number,
	ComputeBudgetMilliseconds: number,
	MaxChunks: number,
	Executor: string,
	WorkerCount: number,
	WorkerTimeoutSeconds: number,
	SpawnPlayers: boolean,
	ShowDebug: boolean,
	ProfileBuild: boolean,
	ProfileCompute: boolean,
	WaterMode: string,
	StreamMode: string,
	StreamLayerId: string,
	ShorelineBlendMeters: number,
}

export type ElevationGrid = {
	Id: string,
	Name: string,
	Attribution: string,
	Latitude: number,
	Longitude: number,
	MinX: number,
	MinZ: number,
	Spacing: number,
	Width: number,
	Height: number,
	MinElevation: number,
	MaxElevation: number,
	Heights: {number},
	Appearance: {Classes: {number}, Rgb: {number}}?,
}

export type Tile = {
	Id: string,
	Column: number,
	Row: number,
	MinX: number,
	MinZ: number,
	Size: number,
}

export type TileData = {
	Tile: Tile,
	Grid: ElevationGrid,
	Water: {any}?,
	WaterColors: {[number]: any}?,
	Streams: {any}?,
}

export type MeshData = {
	Tile: Tile,
	Positions: {Point},
	Normals: {Point},
	Colors: {number},
	Indices: {number},
	SurfaceVertexCount: number,
	SurfaceTriangleCount: number,
	MinHeight: number,
	MaxHeight: number,
	FaceColors: {number}?,
	FaceSurfaces: {string}?,
	FaceRgb: {number}?,
	FaceLandCover: {number}?,
	AppearanceCounts: {[string]: number}?,
	Streams: {any}?,
	StreamMesh: any?,
	StreamComputeMilliseconds: number?,
	WaterTriangleCount: number?,
}

export type VisualOptions = {
	Center: Point,
	SurfaceType: string,
	Material: string,
}

export type Checkpoint = (ForceYield: boolean?, OnCallYield: ((number) -> ())?, LimitMilliseconds: number?) -> ()

export type ComputeProfile = {
	SetPhase: (self: ComputeProfile, Name: string) -> (),
}

export type BuildProfile = {
	SetPhase: (self: BuildProfile, Name: string) -> (),
}

return table.freeze({})
