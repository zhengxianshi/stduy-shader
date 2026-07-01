Shader "Unlit/stype water"
{
    Properties
    {
        _smoonthness("smoonthness", Range(0, 1)) = 0.7
        _Deplacement("Deplacement", Range(0, 4)) = 1
        _Metallic("Metallic", Float) = 0
        _Depth_Eage_1("Depth Eage 1", Float) = 0
        _Depth_Eage_2("Depth Eage 2", Float) = 0
        _Shadow_color("Shadow color", Color) = (0.07780345, 0.8773585, 0.3535819, 0)
        _Deep_color("Deep color", Color) = (0.07710925, 0.7169812, 0.6468363, 0)
        _form_scale("form scale", Float) = 0.5
        [NoScaleOffset]_Form_Texture("Form Texture", 2D) = "white" {}
        _Form_color("Form color", Color) = (0.9433962, 0.9433962, 0.9433962, 0)
        [NoScaleOffset]_main_normaolii_texture("main normaolii texture", 2D) = "white" {}
        _normal_texture_scale("normal texture scale", Vector) = (1, 1, 0, 0)
        _normal_strength("normal strength", Range(0, 3)) = 0.5
        [NoScaleOffset]_Second_normal_texture("Second normal texture", 2D) = "white" {}
        _second_normal_scale("second normal scale", Vector) = (-1, -1, 0, 0)
        _wave_dir("wave dir", Vector) = (5, 0.5, 0, 0)
        _wave_speed("wave speed", Float) = 1
        _Refraction_scale("Refraction scale", Float) = 1
        _Refraction_speed("Refraction speed", Range(0, 1)) = 0.1
        _Refraction_strength("Refraction strength", Float) = 0.1
        [HideInInspector]_QueueOffset("_QueueOffset", Float) = 0
        [HideInInspector]_QueueControl("_QueueControl", Float) = -1
        [HideInInspector][NoScaleOffset]unity_Lightmaps("unity_Lightmaps", 2DArray) = "" {}
        [HideInInspector][NoScaleOffset]unity_LightmapsInd("unity_LightmapsInd", 2DArray) = "" {}
        [HideInInspector][NoScaleOffset]unity_ShadowMasks("unity_ShadowMasks", 2DArray) = "" {}
    }

    SubShader
    {
        Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Transparent" "Queue"="Transparent" }

        Pass
        {
            Name "Forward"
            Tags { "LightMode"="UniversalForward" }

            Cull Off
            Blend One OneMinusSrcAlpha, One OneMinusSrcAlpha
            ZTest LEqual
            ZWrite Off

            HLSLPROGRAM

            #pragma target 2.0
            #pragma multi_compile_instancing
            #pragma multi_compile_fog
            #pragma vertex vert
            #pragma fragment frag

            #pragma multi_compile _ LIGHTMAP_ON
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
            #pragma multi_compile _ _ADDITIONAL_LIGHTS
            #pragma multi_compile_fragment _ _ADDITIONAL_LIGHT_SHADOWS
            #pragma multi_compile_fragment _ _SHADOWS_SOFT
            #pragma multi_compile _ SHADOWS_SHADOWMASK
            #pragma multi_compile_fragment _ _SCREEN_SPACE_OCCLUSION
            #pragma multi_compile_fragment _ _LIGHT_COOKIES

            #define _NORMALMAP 1
            #define _SURFACE_TYPE_TRANSPARENT 1
            #define _ALPHAPREMULTIPLY_ON 1

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"
            #include "Packages/com.unity.render-pipelines.core/ShaderLibrary/Hashes.hlsl"

            // ── Textures ───────────────────────────────────

            TEXTURE2D(_Form_Texture);            SAMPLER(sampler_Form_Texture);
            TEXTURE2D(_main_normaolii_texture);  SAMPLER(sampler_main_normaolii_texture);
            TEXTURE2D(_Second_normal_texture);   SAMPLER(sampler_Second_normal_texture);
            TEXTURE2D_X(_CameraDepthTexture);    SAMPLER(sampler_CameraDepthTexture);
            TEXTURE2D_X(_CameraOpaqueTexture);   SAMPLER(sampler_CameraOpaqueTexture);

            float _Depth_Eage_1, _Depth_Eage_2, _form_scale, _wave_speed;
            float _normal_strength, _smoonthness, _Deplacement, _Metallic;
            float _Refraction_scale, _Refraction_speed, _Refraction_strength;
            float4 _Shadow_color, _Deep_color, _Form_color;
            float2 _normal_texture_scale, _second_normal_scale, _wave_dir;

            // ── Helpers ────────────────────────────────────

            float _GradientNoise(float2 UV, float3 Scale)
            {
                float2 p = UV * Scale.xy;
                float2 ip = floor(p), fp = frac(p);
                float x; Hash_Tchou_2_1_float(ip, x);
                float d00 = dot(normalize(float2(x - floor(x + 0.5), abs(x) - 0.5)), fp);
                Hash_Tchou_2_1_float(ip + float2(0, 1), x);
                float d01 = dot(normalize(float2(x - floor(x + 0.5), abs(x) - 0.5)), fp - float2(0, 1));
                Hash_Tchou_2_1_float(ip + float2(1, 0), x);
                float d10 = dot(normalize(float2(x - floor(x + 0.5), abs(x) - 0.5)), fp - float2(1, 0));
                Hash_Tchou_2_1_float(ip + float2(1, 1), x);
                float d11 = dot(normalize(float2(x - floor(x + 0.5), abs(x) - 0.5)), fp - float2(1, 1));
                fp = fp * fp * fp * (fp * (fp * 6 - 15) + 10);
                return lerp(lerp(d00, d01, fp.y), lerp(d10, d11, fp.y), fp.x) + 0.5;
            }

            float3 _NormalFromHeight(float In, float Strength, float3 Position, float3x3 TBN)
            {
                float3 dPdx = ddx(Position), dPdy = ddy(Position);
                float3 crossX = cross(TBN[2].xyz, dPdx), crossY = cross(dPdy, TBN[2].xyz);
                float sgn = dot(dPdx, crossY) < 0.0 ? -1.0 : 1.0;
                float surface = sgn / max(0.000000000000001192093f, abs(dot(dPdx, crossY)));
                float3 grad = surface * (ddx(In) * crossY + ddy(In) * crossX);
                return TransformWorldToTangent(SafeNormalize(TBN[2].xyz - Strength * grad), TBN);
            }

            float _SceneDepth(float2 UV)
            {
                float raw = SAMPLE_TEXTURE2D_X(_CameraDepthTexture, sampler_CameraDepthTexture, UV).r;
                if (unity_OrthoParams.w == 1.0)
                    return LinearEyeDepth(ComputeWorldSpacePosition(UV, raw, UNITY_MATRIX_I_VP), UNITY_MATRIX_V);
                return LinearEyeDepth(raw, _ZBufferParams);
            }

            float3 _NormalFromTex(TEXTURE2D_PARAM(Tex, Sam), float2 UV, float Offset, float Strength)
            {
                Offset = Offset * Offset * Offset * 0.1;
                float n  = SAMPLE_TEXTURE2D(Tex, Sam, UV);
                float nu = SAMPLE_TEXTURE2D(Tex, Sam, float2(UV.x + Offset, UV.y));
                float nv = SAMPLE_TEXTURE2D(Tex, Sam, float2(UV.x, UV.y + Offset));
                return normalize(cross(float3(1, 0, (nu - n) * Strength), float3(0, 1, (nv - n) * Strength)));
            }

            float3 _NormalStrength(float3 In, float Strength)
            {
                return float3(In.rg * Strength, lerp(1, In.b, saturate(Strength)));
            }

            // ── Vertex ──────────────────────────────────────

            struct Attributes
            {
                float3 positionOS : POSITION;
                float3 normalOS   : NORMAL;
                float4 tangentOS  : TANGENT;
                float2 uv         : TEXCOORD0;
                float2 lightmapUV : TEXCOORD1;
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float2 uv         : TEXCOORD0;
                float3 positionWS : TEXCOORD1;
                float3 normalWS   : TEXCOORD2;
                float4 tangentWS  : TEXCOORD3;
                float3 viewDirWS  : TEXCOORD4;
                float4 shadowCoord: TEXCOORD5;
                float4 screenPos  : TEXCOORD6;
                half3  vertexSH   : TEXCOORD7;
                float2 lightmapUV : TEXCOORD8;
                half   fogFactor  : TEXCOORD9;
            };

            Varyings vert(Attributes input)
            {
                Varyings output = (Varyings)0;

                // Wave displacement (matches ShaderGraph VertexDescription)
                float2 waveUV = input.uv * _normal_texture_scale + _wave_dir * (_wave_speed * _Time.y * 0.02);
                float h = SAMPLE_TEXTURE2D_LOD(_main_normaolii_texture, sampler_main_normaolii_texture, waveUV, 0).r;
                float3 worldPos = TransformObjectToWorld(input.positionOS);
                worldPos.y += h * _Deplacement;
                float3 objectPos = TransformWorldToObject(worldPos);

                VertexPositionInputs posInput = GetVertexPositionInputs(objectPos);
                VertexNormalInputs   nrmInput = GetVertexNormalInputs(input.normalOS, input.tangentOS);

                output.positionCS  = posInput.positionCS;
                output.positionWS  = posInput.positionWS;
                output.normalWS    = nrmInput.normalWS;
                output.tangentWS   = float4(nrmInput.tangentWS, input.tangentOS.w);
                output.viewDirWS   = GetWorldSpaceNormalizeViewDir(posInput.positionWS);
                output.shadowCoord = TransformWorldToShadowCoord(posInput.positionWS);
                output.screenPos   = ComputeScreenPos(posInput.positionCS);
                output.fogFactor   = ComputeFogFactor(posInput.positionCS.z);
                output.uv          = input.uv;

                OUTPUT_LIGHTMAP_UV(input.lightmapUV, unity_LightmapST, output.lightmapUV);
                OUTPUT_SH(output.normalWS, output.vertexSH);

                return output;
            }

            // ── Fragment ────────────────────────────────────

            half4 frag(Varyings input) : SV_Target
            {
                float3x3 TBN = float3x3(input.tangentWS.xyz, cross(input.normalWS, input.tangentWS.xyz) * (input.tangentWS.w > 0.0 ? 1.0 : -1.0) * GetOddNegativeScale(), input.normalWS);

                // ── Refraction (GradientNoise → NormalFromHeight) ──
                float2 noiseUV = input.uv * _Refraction_scale + _Time.y * _Refraction_speed;
                float noise = _GradientNoise(noiseUV, 10);
                float3 noiseNormal = _NormalFromHeight(noise, _Refraction_strength * 0.1, input.positionWS, TBN);

                // ── Depth gate ──
                float2 screenUV = input.screenPos.xy / input.screenPos.w;
                float depthGate = step(-_SceneDepth(screenUV + noiseNormal.xy), 0);

                // ── Scene color (refracted) ──
                float2 refractUV = screenUV + noiseNormal.xy * depthGate;
                float3 sceneColor = SAMPLE_TEXTURE2D_X(_CameraOpaqueTexture, sampler_CameraOpaqueTexture, clamp(refractUV, 0, 1)).rgb;

                // ── Depth color blend ──
                float sceneEyeDepth = _SceneDepth(refractUV);
                float waterEyeDepth = input.screenPos.w;
                float depthFactor = smoothstep(_Depth_Eage_1, _Depth_Eage_2, sceneEyeDepth - waterEyeDepth);
                float4 waterColor = lerp(_Shadow_color, _Deep_color, depthFactor);
                float3 refractBlend = lerp(sceneColor, waterColor.rgb, waterColor.a);

                // ── Foam ──
                float2 foamUV = input.uv * _form_scale + _Time.y * 0.01;
                float4 foamTex = SAMPLE_TEXTURE2D(_Form_Texture, sampler_Form_Texture, foamUV);
                float3 foamMask = step(depthFactor, foamTex).rgb;
                float3 baseColor = lerp(refractBlend, _Form_color.rgb, foamMask);

                // ── Dual normal maps ──
                float2 waveOff = _wave_dir * (_wave_speed * _Time.y * 0.02);
                float3 mainN   = _NormalFromTex(TEXTURE2D_ARGS(_main_normaolii_texture, sampler_main_normaolii_texture), input.uv * _normal_texture_scale + waveOff, 0.5, 8);
                float3 secondN = _NormalFromTex(TEXTURE2D_ARGS(_Second_normal_texture, sampler_Second_normal_texture), input.uv * _second_normal_scale + waveOff, 0.5, 8);
                float3 normalTS = _NormalStrength(mainN + secondN, lerp(0, _normal_strength, depthFactor));
                float3 worldNormal = normalize(mul(normalTS, TBN));

                // ── PBR (matches ShaderGraph master stack) ──
                InputData inputData = (InputData)0;
                inputData.positionWS = input.positionWS;
                inputData.normalWS = worldNormal;
                inputData.viewDirectionWS = normalize(input.viewDirWS);
                #if defined(REQUIRES_VERTEX_SHADOW_COORD_INTERPOLATOR)
                inputData.shadowCoord = input.shadowCoord;
                #else
                inputData.shadowCoord = float4(0, 0, 0, 0);
                #endif
                inputData.fogCoord = input.fogFactor;
                inputData.vertexLighting = half3(0, 0, 0);
                inputData.bakedGI = SAMPLE_GI(input.lightmapUV, input.vertexSH, worldNormal);
                inputData.normalizedScreenSpaceUV = GetNormalizedScreenSpaceUV(input.positionCS);
                inputData.shadowMask = SAMPLE_SHADOWMASK(input.lightmapUV);

                SurfaceData surfaceData = (SurfaceData)0;
                surfaceData.albedo = baseColor;
                surfaceData.specular = half3(0, 0, 0);
                surfaceData.metallic = _Metallic;
                surfaceData.smoothness = _smoonthness;
                surfaceData.normalTS = normalTS;
                surfaceData.occlusion = 1;
                surfaceData.emission = half3(0, 0, 0);
                surfaceData.alpha = 1;
                surfaceData.clearCoatMask = 0;
                surfaceData.clearCoatSmoothness = 0;

                half4 color = UniversalFragmentPBR(inputData, surfaceData);
                return color;
            }
            ENDHLSL
        }
    }
    FallBack "Hidden/Shader Graph/FallbackError"
}