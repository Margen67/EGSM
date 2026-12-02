local depthWriteMat = CreateMaterial( "egsm/depthmat", "DepthWrite", {
  ["$no_fullbright"] = "1",
  ["$color_depth"] = "1",
  ["$alpha_test"] = "0",
} )
local fixResolvedfullframedepthMat

-- Debugging aid for the water/flicker problem (created in __INIT, once the Lua includes exist).
local skipCV

local bDepthPass = false
local halo = {}
local render = render

MaterialOverride 	   =  	MaterialOverride or render.MaterialOverride
BrushMaterialOverride  = 	BrushMaterialOverride or render.BrushMaterialOverride 
WorldMaterialOverride  = 	WorldMaterialOverride or render.WorldMaterialOverride 
ModelMaterialOverride  = 	ModelMaterialOverride or render.ModelMaterialOverride 

local MaterialOverride = MaterialOverride
local BrushMaterialOverride = BrushMaterialOverride
local WorldMaterialOverride = WorldMaterialOverride
local ModelMaterialOverride = ModelMaterialOverride

local MatMaterialOverride 
local MatBrushMaterialOverride
local MatWorldMaterialOverride
local MatModelMaterialOverride

function render.MaterialOverride(m)
	MatMaterialOverride = m
	if bDepthPass then return end
	MaterialOverride(m)
end

function render.BrushMaterialOverride(m)
	MatBrushMaterialOverride = m
	if bDepthPass then return end
	BrushMaterialOverride(m)
end

function render.WorldMaterialOverride(m)
	MatWorldMaterialOverride = m
	if bDepthPass then return end
	WorldMaterialOverride(m)
end
function render.ModelMaterialOverride(m)
	MatModelMaterialOverride = m
	if bDepthPass then return end
	ModelMaterialOverride(m)
end

local function dummyFn() end

local PushRenderTarget  = 	render.PushRenderTarget
local PopRenderTarget  = 	render.PopRenderTarget
local rClear  = render.Clear
local depthRT = render.GetResolvedFullFrameDepth()
local hRender = dummyFn
local BeginDepthPass = shaderlib.BeginDepthPass
local EndDepthPass = shaderlib.EndDepthPass
local RenderView = render.RenderView
local rClearDepth = render.ClearDepth
local resolvedDepthRT = render.GetResolvedFullFrameDepth()
local band = bit.band
local logCount = 0
local function PreDrawEffectsHK() 
	if bDepthPass then return end
	local skip = skipCV and skipCV:GetInt() or 0

	if band(skip, 32) ~= 0 then
		if logCount < 40 then
			logCount = logCount + 1
			local rt = render.GetRenderTarget()
			print(string.format("[EGSM] NeedsDepthPass: frame %d, render target %s", FrameNumber(), rt and rt:GetName() or "<none>"))
		end
	else
		logCount = 0
	end

	-- Only the main view (no render target bound): the engine also runs this hook for its other world views.
	if band(skip, 16) ~= 0 and render.GetRenderTarget() then return end

	if band(skip, 1) == 0 then
		bDepthPass = true
		
		halo.Render = dummyFn
		
		MaterialOverride( depthWriteMat )
		BrushMaterialOverride( depthWriteMat )
		WorldMaterialOverride( depthWriteMat )
		ModelMaterialOverride( depthWriteMat )
		
		BeginDepthPass(math.floor(band(skip, 12) / 4))
			rClear(0,0,0,0) 
			
			rClear(0,0,0,0)
			
			rClear(0,0,0,0) 

			RenderView()
		EndDepthPass()

		MaterialOverride(MatMaterialOverride)
		BrushMaterialOverride(MatBrushMaterialOverride)
		WorldMaterialOverride(MatWorldMaterialOverride)
		ModelMaterialOverride(MatModelMaterialOverride)
		
		halo.Render = hRender
		bDepthPass = false
	end
	
	if band(skip, 2) == 0 then
		render.PushRenderTarget(resolvedDepthRT)
			render.Clear(0,0,0,0, true, true)
			render.SetMaterial(fixResolvedfullframedepthMat)
			render.DrawScreenQuad()
		render.PopRenderTarget()
	end
end

local zero_vec = Vector(0,0,0)
local min,max = zero_vec, zero_vec

function shaderlib.__INIT()
	skipCV = CreateClientConVar and CreateClientConVar("egsm_depthpass_skip", "0", false, false, "EGSM debug, add up: 1 = skip the depth render, 2 = skip the resolved depth fix, 4 = leave mat_drawwater/r_drawtranslucentworld alone, 8 = no studio depth override, 16 = only run in the main view (no render target), 32 = log each call")
	halo = halo
	hRender = halo.Render
	
	hook.Add("PreRender", "!!!EGSM_ImTooLazy", function() 
		MatMaterialOverride 	 = nil
		MatBrushMaterialOverride = nil
		MatWorldMaterialOverride = nil
		MatModelMaterialOverride = nil
	end)	
	hook.Add("PreDrawViewModel", "!!!EGSM_ImTooLazy", function() if bDepthPass then rClearDepth() end end)	
	hook.Add("NeedsDepthPass", "!!!EGSM_ImTooLazy", PreDrawEffectsHK)
	
	hook.Add("PostDraw2DSkyBox", "!!!EGSM_ImTooLazy", function()
		local rt = render.GetRenderTarget()
		if !rt or rt:GetName() != "egsm_skyboxrt" 
		then  
			return
		end
		cam.Start3D( zero_vec, EyeAngles() )
		min,max = game.GetWorld():GetModelBounds()
	
		render.SetMaterial( depthWriteMat )
		
		render.DrawBox( zero_vec, angle_zero, max, min, color_white )
		cam.End3D()
	end)
	
	
	shaderlib.CompileVertexShader("FixResolvedfullframedepthVS", 0, [==[
	#include "common_vs_fxc.h"
	struct VS_INPUT
	{
		float4 vPos					: POSITION;
		float4 vTexCoord				: TEXCOORD0;
	};

	struct VS_OUTPUT
	{
		float4 projPosSetup	: POSITION;
		float4 vTexCoord				: TEXCOORD0;
	};

	VS_OUTPUT main( const VS_INPUT v )
	{
		VS_OUTPUT o = (VS_OUTPUT)0;
		o.projPosSetup = mul( v.vPos, cViewProj );
		o.vTexCoord = v.vTexCoord;
		return o;
	}
	]==]) 

	shaderlib.CompilePixelShader("FixResolvedfullframedepthPS", 0, [==[
	sampler WDBuffer : register(s0);

	struct PS_IN
	{
		float2 vTexCoord				: TEXCOORD0;
	};

	float4 main(PS_IN i ) : COLOR
	{
		return float4((1/tex2D(WDBuffer, i.vTexCoord).w)/4000,0,0,1);
	};  
	]==])


	local shader = shaderlib.NewShader("FixResolvedfullframedepth")
	 
	shader:SetPixelShader("FixResolvedfullframedepthPS")
	shader:SetVertexShader("FixResolvedfullframedepthVS")

	shader:SetParamDefValue(PARAM_BASETEXTURE, "_rt_WPNDepth")
	shader:BindTexture(0, PARAM_BASETEXTURE)

	fixResolvedfullframedepthMat = CreateMaterial("EGSMFixResolvedfullframedepth", "FixResolvedfullframedepth", {} )
end