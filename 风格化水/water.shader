Shader "Custom/RealisticWater"
{
    Properties
    {
        [MainColor] _BaseColor ("Base Color", Color) = (0.08, 0.25, 0.42, 0.8)

        // ── Main Normal: Wind Noise.jpg ────────────────────────
        [NoScaleOffset] _main_normaolii_texture ("Main Normal (Wind Noise)", 2D) = "bump" {}
        _normal_strength       ("Normal Strength", Range(0, 3)) = 0.51
        _normal_texture_scale  ("Normal Tiling", Vector) = (1, 1, 0, 0)
        _wave_dir              ("Wave Direction / Speed", Vector) = (5, 0.5, 0, 0)

        // ── Second Normal: Water.jpg ──────────────────────────
        [NoScaleOffset] _Second_normal_texture ("Second Normal (Water)", 2D) = "bump" {}
        _second_normal_scale ("Second Normal Tiling", Vector) = (-1, -1, 0, 0)
        _second_normal_speed ("Second Normal Speed", Float) = 0.08

        // ── Shore Foam: Form.png ──────────────────────────────
        [NoScaleOffset] _Form_Texture ("Foam Texture (Form)", 2D) = "white" {}
        [HDR] _Form_color ("Foam Color", Color) = (1, 1, 1, 1)
        _form_scale  ("Foam Tiling", Float) = 3
        _form_speed  ("Foam Speed", Float) = 0.1

        // ── Depth-based Water Color ───────────────────────────
        _Depth_Eage_1 ("Depth Edge Shallow", Range(0.01, 5)) = 0.04
        _Depth_Eage_2 ("Depth Edge Deep", Range(0.1, 20)) = 6.74
        _Deep_color   ("Deep Color", Color) = (0.13, 0.68, 0.61, 0.34)
        _Shadow_color ("Shadow Color (Shallow Tint)", Color) = (0.43, 0.97, 0.65, 0.31)

        // ── Refraction ────────────────────────────────────────
        _Refraction_strength ("Refraction Strength", Range(0, 0.5)) = 0.2
        _Refraction_speed    ("Refraction Speed", Float) = 0.117
        _Refraction_scale    ("Refraction Scale", Float) = 1

        // ── PBR Surface ───────────────────────────────────────
        _smoonthness ("Smoothness", Range(0, 1)) = 0.701
        _Metallic    ("Metallic", Range(0, 1)) = 0

        // ── Vertex Waves ──────────────────────────────────────
        _Deplacement    ("Wave Displacement", Range(0, 1)) = 0.87
        _wave_speed     ("Wave Speed", Float) = 2
        _wave_frequency ("Wave Frequency", Float) = 2
    }

    SubShader
    {
        Tags
        {
            "RenderType" = "Transparent"
            "RenderPipeline" = "UniversalPipeline"
            "Queue" = "Transparent"
        }
        LOD 300

        Pass
        {
            Name "ForwardLit"
            Tags { "LightMode" = "UniversalForward" }

            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            Cull Back

            HLSLPROGRAM
            #pragma vertex WaterVert
            #pragma fragment WaterFrag

            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE
            #pragma multi_compile _ _ADDITIONAL_LIGHTS_VERTEX _ADDITIONAL_LIGHTS
            #pragma multi_compile _ _ADDITIONAL_LIGHT_SHADOWS
            #pragma multi_compile _ _SHADOWS_SOFT
            #pragma multi_compile _ _CAMERA_DEPTH_TEXTURE
            #pragma multi_compile_fog

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareDepthTexture.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareOpaqueTexture.hlsl"

            // ── Textures ──────────────────────────────────────
            TEXTURE2D(_main_normaolii_texture); SAMPLER(sampler_main_normaolii_texture);
            TEXTURE2D(_Second_normal_texture);  SAMPLER(sampler_Second_normal_texture);
            TEXTURE2D(_Form_Texture);           SAMPLER(sampler_Form_Texture);

            // Normals
            float  _normal_strength;
            float2 _normal_texture_scale;
            float2 _wave_dir;
            float2 _second_normal_scale;
            float  _second_normal_speed;

            // Foam
            float4 _Form_color;
            float  _form_scale, _form_speed;

            // Depth & color
            float  _Depth_Eage_1, _Depth_Eage_2;
            float4 _Deep_color, _Shadow_color;

            // Refraction
            float _Refraction_strength, _Refraction_speed, _Refraction_scale;

            // PBR
            float _smoonthness, _Metallic;

            // Waves
            float _Deplacement, _wave_speed, _wave_frequency;

            // Base
            float4 _BaseColor;

            // ── Gradient Noise (inline, matches Shader Graph) ──
            float2 _GradientNoise_Dir(float2 p)
            {
                p = p % 289;
                float x = (34 * p.x + 1) * p.x % 289 + p.y;
                x = (34 * x + 1) * x % 289;
                x = frac(x / 41.64) * 2 - 1;
                return float2(x - floor(x + 0.5), x - floor(x + 0.5));
            }

            float _GradientNoise(float2 p)
            {
                float2 ip = floor(p);
                float2 fp = frac(p);
                float d00 = dot(_GradientNoise_Dir(ip), fp);
                float d01 = dot(_GradientNoise_Dir(ip + float2(0, 1)), fp - float2(0, 1));
                float d10 = dot(_GradientNoise_Dir(ip + float2(1, 0)), fp - float2(1, 0));
                float d11 = dot(_GradientNoise_Dir(ip + float2(1, 1)), fp - float2(1, 1));
                fp = fp * fp * (3 - 2 * fp);
                return lerp(lerp(d00, d01, fp.y), lerp(d10, d11, fp.y), fp.x);
            }

            float3 _NormalFromHeight(float2 uv, float strength)
            {
                float eps = 0.004;
                float hL = _GradientNoise(uv - float2(eps, 0));
                float hR = _GradientNoise(uv + float2(eps, 0));
                float hD = _GradientNoise(uv - float2(0, eps));
                float hU = _GradientNoise(uv + float2(0, eps));
                float dx = (hR - hL) / (2 * eps);
                float dy = (hU - hD) / (2 * eps);
                return float3(-dx * strength, -dy * strength, 1);
            }

            // ── Vertex ────────────────────────────────────────
            struct Attributes
            {
                float4 positionOS : POSITION;
                float3 normalOS   : NORMAL;
                float4 tangentOS  : TANGENT;
                float2 uv         : TEXCOORD0;
            };

            struct Varyings
            {
                float4 positionCS  : SV_POSITION;
                float2 uv          : TEXCOORD0;
                float3 positionWS  : TEXCOORD1;
                float3 normalWS    : TEXCOORD2;
                float3 tangentWS   : TEXCOORD3;
                float3 bitangentWS : TEXCOORD4;
                float3 viewDirWS   : TEXCOORD5;
                float4 shadowCoord : TEXCOORD6;
                float4 screenPos   : TEXCOORD7;
                half3  fogCoord    : TEXCOORD8;
            };

            Varyings WaterVert(Attributes input)
            {
                Varyings output = (Varyings)0;

                float3 pos   = input.positionOS.xyz;
                float2 uv    = input.uv;
                float  phase = _Time.y * _wave_speed;

                // Multi-octave Gerstner-inspired waves (driven by _wave_dir)
                float2 wDir = normalize(_wave_dir + 0.001);
                float w1 = sin(dot(uv, wDir) * _wave_frequency + phase)
                         * cos(uv.y * _wave_frequency * 0.7 + phase * 1.3);
                float w2 = sin(dot(uv, wDir) * _wave_frequency * 2.4 + phase * 1.6)
                         * cos(uv.y * _wave_frequency * 1.8 + phase * 0.6) * 0.5;
                float w3 = sin(uv.x * _wave_frequency * 4.0 + phase * 0.4)
                         * sin(uv.y * _wave_frequency * 3.5 + phase * 0.9) * 0.25;
                pos.y += (w1 + w2 + w3) * _Deplacement * 0.1;

                VertexPositionInputs posInputs  = GetVertexPositionInputs(pos);
                VertexNormalInputs   normInputs = GetVertexNormalInputs(input.normalOS, input.tangentOS);

                output.positionCS  = posInputs.positionCS;
                output.positionWS  = posInputs.positionWS;
                output.normalWS    = normInputs.normalWS;
                output.tangentWS   = normInputs.tangentWS;
                output.bitangentWS = normInputs.bitangentWS;
                output.viewDirWS   = GetWorldSpaceNormalizeViewDir(posInputs.positionWS);
                output.uv          = uv;
                output.shadowCoord = TransformWorldToShadowCoord(posInputs.positionWS);
                output.screenPos   = ComputeScreenPos(posInputs.positionCS);
                output.fogCoord    = ComputeFogFactor(output.positionCS.z);
                return output;
            }

            // ── Fragment ──────────────────────────────────────
            float4 WaterFrag(Varyings input) : SV_Target
            {
                float2 screenUV      = input.screenPos.xy / input.screenPos.w;
                float  waterEyeDepth = input.screenPos.w;

                // ══════════════════════════════════════════════
                //  Gradient Noise → NormalFromHeight (refraction distortion)
                //  Mirrors the water graph: GradientNoise with
                //  TilingAndOffset(UV, Time * _Refraction_speed)
                // ══════════════════════════════════════════════
                float2 distortUV = input.uv * _Refraction_scale + _Time.y * _Refraction_speed;
                float3 noiseNormal = _NormalFromHeight(distortUV, _Refraction_strength);

                // ══════════════════════════════════════════════
                //  Scene Depth (offset by noise for accurate edges)
                // ══════════════════════════════════════════════
                float2 depthUV = screenUV + noiseNormal.xy * _Refraction_strength * 0.5;
            #ifdef _CAMERA_DEPTH_TEXTURE
                float sceneRawDepth = SAMPLE_TEXTURE2D_X(_CameraDepthTexture, sampler_CameraDepthTexture, depthUV).r;
                float sceneEyeDepth = LinearEyeDepth(sceneRawDepth, _ZBufferParams);
                float depthDiff     = sceneEyeDepth - waterEyeDepth;
            #else
                float depthDiff     = 10;
            #endif

                float depthFactor = smoothstep(_Depth_Eage_1, _Depth_Eage_2, depthDiff);

                // ══════════════════════════════════════════════
                //  Refraction: SceneColor offset by noise normal
                //  Mirrors the water graph: SceneColor sampled
                //  with ScreenPosition + noise offset
                // ══════════════════════════════════════════════
                float2 refractUV = screenUV + noiseNormal.xy * _Refraction_strength;
                refractUV = clamp(refractUV, 0.001, 0.999);
                float3 sceneColor = SAMPLE_TEXTURE2D_X(_CameraOpaqueTexture, sampler_CameraOpaqueTexture, refractUV).rgb;

                // ══════════════════════════════════════════════
                //  Water Color: depth-based lerp
                //  Lerp(Shadow_color, Deep_color, smoothstep(Edge1, Edge2, depthDiff))
                // ══════════════════════════════════════════════
                float3 waterColor = lerp(_Shadow_color.rgb, _Deep_color.rgb, depthFactor);

                // ══════════════════════════════════════════════
                //  Dual Normal Maps (water graph approach)
                //  Wind Noise + Water → Add → normalize
                // ══════════════════════════════════════════════

                // Main normal: Wind Noise, UV animated by _wave_dir * _Time
                float2 mainUV = input.uv * _normal_texture_scale + _Time.y * _wave_dir;
                float3 mainN = UnpackNormalScale(
                    SAMPLE_TEXTURE2D(_main_normaolii_texture, sampler_main_normaolii_texture, mainUV),
                    _normal_strength);

                // Second normal: Water, UV animated opposite direction
                float2 secondUV = input.uv * _second_normal_scale + _Time.y * _second_normal_speed;
                float3 secondN = UnpackNormalScale(
                    SAMPLE_TEXTURE2D(_Second_normal_texture, sampler_Second_normal_texture, secondUV),
                    _normal_strength * 0.5);

                // Whiteout blend → world space
                float3 tangentNormal = normalize(float3(
                    mainN.xy + secondN.xy,
                    mainN.z * secondN.z
                ));
                float3x3 TBN = float3x3(input.tangentWS, input.bitangentWS, input.normalWS);
                float3 worldNormal = normalize(mul(tangentNormal, TBN));

                // ══════════════════════════════════════════════
                //  PBR Lighting (GGX) — replaces master stack
                // ══════════════════════════════════════════════
                float3 viewDir = normalize(input.viewDirWS);
                float  NdotV   = saturate(dot(worldNormal, viewDir));

                Light  mainLight = GetMainLight(input.shadowCoord);
                float3 lightDir  = mainLight.direction;
                float3 lightCol  = mainLight.color;
                float  shadow    = mainLight.shadowAttenuation;
                float3 halfVec   = normalize(lightDir + viewDir);

                float NdotL = saturate(dot(worldNormal, lightDir));
                float NdotH = saturate(dot(worldNormal, halfVec));

                float roughness = (1.0 - _smoonthness) * (1.0 - _smoonthness);
                float a2 = roughness * roughness;
                float dDenom = (NdotH * a2 - NdotH) * NdotH + 1.0;
                float D = a2 / (PI * dDenom * dDenom + 0.0001);
                float ggxL = NdotL * (1.0 - roughness) + roughness;
                float ggxV = NdotV * (1.0 - roughness) + roughness;
                float V = 0.25 / (ggxL * ggxV + 0.0001);
                float3 F0 = lerp(float3(0.04, 0.04, 0.04), _BaseColor.rgb, _Metallic);
                float3 F  = F0 + (1.0 - F0) * pow(1.0 - saturate(dot(halfVec, viewDir)), 5.0);

                float3 specular = lightCol * D * V * F * NdotL * PI;

                // Disney diffuse
                float FD90 = 0.5 + 2.0 * NdotH * NdotH * (1.0 - _smoonthness);
                float FD_L = 1.0 + (FD90 - 1.0) * pow(1.0 - NdotL, 5.0);
                float FD_V = 1.0 + (FD90 - 1.0) * pow(1.0 - NdotV, 5.0);
                float3 diffuse = _BaseColor.rgb * FD_L * FD_V * NdotL * lightCol * shadow * (1.0 - _Metallic);

                float3 ambient = SampleSH(float4(worldNormal, 1)).rgb * 0.25;

                // ══════════════════════════════════════════════
                //  Shoreline Foam (Form.png × depth mask)
                //  Step(smoothstep(Edge1, Edge2, depthDiff), Form texture)
                // ══════════════════════════════════════════════
                float shoreMask = 1.0 - depthFactor; // brightest near shore
                float2 foamUV = input.uv * _form_scale + _Time.y * _form_speed * float2(0.3, 0.2);
                float foamTex = SAMPLE_TEXTURE2D(_Form_Texture, sampler_Form_Texture, foamUV).r;
                float foam = shoreMask * foamTex;

                // Also sample foam at a second scale for variety
                float2 foamUV2 = input.uv * _form_scale * 1.7 - _Time.y * _form_speed * float2(0.2, 0.35);
                float foamTex2 = SAMPLE_TEXTURE2D(_Form_Texture, sampler_Form_Texture, foamUV2).r;
                foam = max(foam, shoreMask * foamTex2 * 0.6);

                // ══════════════════════════════════════════════
                //  Final Composition
                //  base = Lerp(SceneColor, WaterColor, depth)
                //  then apply lighting + foam
                // ══════════════════════════════════════════════
                float waterBlend = saturate(depthFactor * 0.75 + 0.12);
                float3 baseColor = lerp(sceneColor, waterColor, waterBlend);

                float3 litColor = baseColor * (diffuse + ambient) + specular;

                // Fresnel reflection
                float fresnel = pow(1.0 - NdotV, 5.0);
                litColor += fresnel * float3(0.2, 0.4, 0.6) * 0.35;

                // Blend foam
                float3 finalColor = lerp(litColor, _Form_color.rgb, saturate(foam * _Form_color.a));

                // Alpha: depth-aware + fresnel + foam
                float alpha = lerp(0.2, 0.85, saturate(depthFactor * 0.7 + 0.1));
                alpha = lerp(alpha, 1.0, fresnel * 0.5);
                alpha = saturate(alpha + foam * 0.65);

                float4 color = float4(finalColor, alpha);
                color.rgb = MixFog(color.rgb, input.fogCoord);
                return color;
            }
            ENDHLSL
        }

        // ── Shadow Caster ──────────────────────────────────────
        Pass
        {
            Name "ShadowCaster"
            Tags { "LightMode" = "ShadowCaster" }
            ZWrite On ZTest LEqual ColorMask 0
            HLSLPROGRAM
            #pragma vertex ShadowVert
            #pragma fragment ShadowFrag
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.core/ShaderLibrary/CommonMaterial.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Shadows.hlsl"
            float3 _LightDirection;
            struct ShadowAttributes { float4 pos : POSITION; float3 n : NORMAL; };
            struct ShadowVaryings   { float4 pos : SV_POSITION; };
            ShadowVaryings ShadowVert(ShadowAttributes i) {
                ShadowVaryings o;
                float3 p = TransformObjectToWorld(i.pos.xyz);
                o.pos = TransformWorldToHClip(ApplyShadowBias(p, TransformObjectToWorldNormal(i.n), _LightDirection));
            #if UNITY_REVERSED_Z
                o.pos.z = min(o.pos.z, UNITY_NEAR_CLIP_VALUE);
            #else
                o.pos.z = max(o.pos.z, UNITY_NEAR_CLIP_VALUE);
            #endif
                return o;
            }
            half4 ShadowFrag(ShadowVaryings i) : SV_TARGET { return 0; }
            ENDHLSL
        }

        // ── Depth Only ─────────────────────────────────────────
        Pass
        {
            Name "DepthOnly"
            Tags { "LightMode" = "DepthOnly" }
            ZWrite On ColorMask 0
            HLSLPROGRAM
            #pragma vertex DepthVert
            #pragma fragment DepthFrag
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            struct DepthAttributes { float4 pos : POSITION; };
            struct DepthVaryings   { float4 pos : SV_POSITION; };
            DepthVaryings DepthVert(DepthAttributes i) {
                DepthVaryings o;
                o.pos = TransformObjectToHClip(i.pos.xyz);
                return o;
            }
            half4 DepthFrag(DepthVaryings i) : SV_TARGET { return 0; }
            ENDHLSL
        }
    }

    FallBack "Universal Render Pipeline/Lit"
}
