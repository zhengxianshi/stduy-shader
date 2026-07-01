Shader "Unlit/stype water"
{
    Properties
    {
        _smoonthness("Smoothness", Range(0, 1)) = 0.7
        _Metallic("Metallic", Range(0, 1)) = 0
        _Deplacement("Wave height", Range(0, 2)) = 1
        _Depth_Eage_1("Depth shallow", Float) = 0.02
        _Depth_Eage_2("Depth deep", Float) = 6
        _Shadow_color("Shallow color", Color) = (0.43, 0.97, 0.65, 0.3)
        _Deep_color("Deep color", Color) = (0.13, 0.68, 0.61, 0.35)
        _form_scale("Foam tiling", Float) = 0.5
        [NoScaleOffset]_Form_Texture("Foam texture", 2D) = "white" {}
        _Form_color("Foam color", Color) = (1, 1, 1, 0)
        [NoScaleOffset]_main_normaolii_texture("Main normal", 2D) = "white" {}
        _normal_texture_scale("Main normal tiling", Vector) = (1, 1, 0, 0)
        _normal_strength("Normal strength", Range(0, 3)) = 0.5
        [NoScaleOffset]_Second_normal_texture("Second normal", 2D) = "white" {}
        _second_normal_scale("Second normal tiling", Vector) = (-1, -1, 0, 0)
        _wave_dir("Wave direction", Vector) = (5, 0.5, 0, 0)
        _wave_speed("Wave speed", Float) = 1
        _Refraction_scale("Refraction scale", Float) = 1
        _Refraction_speed("Refraction speed", Range(0, 1)) = 0.1
        _Refraction_strength("Refraction strength", Float) = 0.1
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
            ZWrite Off
            ZTest LEqual
            Blend One OneMinusSrcAlpha, One OneMinusSrcAlpha

            HLSLPROGRAM

            #pragma target 2.0
            #pragma vertex vert
            #pragma fragment frag
            #pragma multi_compile_instancing
            #pragma multi_compile_fog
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

            // ── 纹理与参数 ───────────────────────────
            TEXTURE2D(_Form_Texture);           SAMPLER(sampler_Form_Texture);
            TEXTURE2D(_main_normaolii_texture); SAMPLER(sampler_main_normaolii_texture);
            TEXTURE2D(_Second_normal_texture);  SAMPLER(sampler_Second_normal_texture);
            TEXTURE2D_X(_CameraDepthTexture);   SAMPLER(sampler_CameraDepthTexture);
            TEXTURE2D_X(_CameraOpaqueTexture);  SAMPLER(sampler_CameraOpaqueTexture);

            float  _Depth_Eage_1, _Depth_Eage_2, _form_scale, _wave_speed;
            float  _normal_strength, _smoonthness, _Deplacement, _Metallic;
            float  _Refraction_scale, _Refraction_speed, _Refraction_strength;
            float4 _Shadow_color, _Deep_color, _Form_color;
            float2 _normal_texture_scale, _second_normal_scale, _wave_dir;

            // ════════════════════════════════════════════
            // 1. 梯度噪声 — 从 UV 生成伪随机值，驱动折射法线
            // ════════════════════════════════════════════
            float _GradientNoise(float2 UV, float3 Scale)
            {
                float2 p = UV * Scale.xy;
                float2 ip = floor(p), fp = frac(p);
                float x;

                Hash_Tchou_2_1_float(ip, x);
                float d00 = dot(normalize(float2(x - floor(x + 0.5), abs(x) - 0.5)), fp);

                Hash_Tchou_2_1_float(ip + float2(0, 1), x);
                float d01 = dot(normalize(float2(x - floor(x + 0.5), abs(x) - 0.5)), fp - float2(0, 1));

                Hash_Tchou_2_1_float(ip + float2(1, 0), x);
                float d10 = dot(normalize(float2(x - floor(x + 0.5), abs(x) - 0.5)), fp - float2(1, 0));

                Hash_Tchou_2_1_float(ip + float2(1, 1), x);
                float d11 = dot(normalize(float2(x - floor(x + 0.5), abs(x) - 0.5)), fp - float2(1, 1));

                fp = fp * fp * fp * (fp * (fp * 6 - 15) + 10); // 五次平滑阶跃
                return lerp(lerp(d00, d01, fp.y), lerp(d10, d11, fp.y), fp.x) + 0.5;
            }

            // ════════════════════════════════════════════
            // 2. 高度转法线 — 通过屏幕空间导数将标量高度场转为切线空间法线
            // ════════════════════════════════════════════
            float3 _NormalFromHeight(float In, float Strength, float3 Position, float3x3 TBN)
            {
                float3 dPdx = ddx(Position), dPdy = ddy(Position);
                float3 crossX = cross(TBN[2].xyz, dPdx);
                float3 crossY = cross(dPdy, TBN[2].xyz);
                float det = dot(dPdx, crossY);
                float surface = (det < 0.0 ? -1.0 : 1.0) / max(1.192093e-15, abs(det));
                float3 grad = surface * (ddx(In) * crossY + ddy(In) * crossX);
                return TransformWorldToTangent(SafeNormalize(TBN[2].xyz - Strength * grad), TBN);
            }

            // ════════════════════════════════════════════
            // 3. 场景深度 — 屏幕 UV 处的眼空间线性深度
            // ════════════════════════════════════════════
            float _SceneDepth(float2 UV)
            {
                float raw = SAMPLE_TEXTURE2D_X(_CameraDepthTexture, sampler_CameraDepthTexture, UV).r;
                if (unity_OrthoParams.w == 1.0)
                    return LinearEyeDepth(ComputeWorldSpacePosition(UV, raw, UNITY_MATRIX_I_VP), UNITY_MATRIX_V);
                return LinearEyeDepth(raw, _ZBufferParams);
            }

            // ════════════════════════════════════════════
            // 4. 纹理转法线 — Sobel 采样高度图，从斜率计算切线空间法线
            // ════════════════════════════════════════════
            float3 _NormalFromTex(TEXTURE2D_PARAM(Tex, Sam), float2 UV, float Offset, float Strength)
            {
                Offset = Offset * Offset * Offset * 0.1;
                float n  = SAMPLE_TEXTURE2D(Tex, Sam, UV);
                float nu = SAMPLE_TEXTURE2D(Tex, Sam, float2(UV.x + Offset, UV.y));
                float nv = SAMPLE_TEXTURE2D(Tex, Sam, float2(UV.x, UV.y + Offset));
                return normalize(cross(
                    float3(1, 0, (nu - n) * Strength),
                    float3(0, 1, (nv - n) * Strength)));
            }

            // ── 顶点着色器 ──────────────────────────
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
                float4 positionCS  : SV_POSITION;
                float2 uv          : TEXCOORD0;
                float3 positionWS  : TEXCOORD1;
                float3 normalWS    : TEXCOORD2;
                float4 tangentWS   : TEXCOORD3;
                float3 viewDirWS   : TEXCOORD4;
                float4 shadowCoord : TEXCOORD5;
                float4 screenPos   : TEXCOORD6;
                half3  vertexSH    : TEXCOORD7;
                float2 lightmapUV  : TEXCOORD8;
                half   fogFactor   : TEXCOORD9;
            };

            Varyings vert(Attributes input)
            {
                Varyings o = (Varyings)0;

                float2 waveUV = input.uv * _normal_texture_scale + _wave_dir * (_wave_speed * _Time.y * 0.02);
                float3 worldPos = TransformObjectToWorld(input.positionOS);
                worldPos.y += SAMPLE_TEXTURE2D_LOD(_main_normaolii_texture, sampler_main_normaolii_texture, waveUV, 0).r * _Deplacement;

                VertexPositionInputs pi = GetVertexPositionInputs(TransformWorldToObject(worldPos));
                VertexNormalInputs   ni = GetVertexNormalInputs(input.normalOS, input.tangentOS);

                o.positionCS  = pi.positionCS;
                o.positionWS  = pi.positionWS;
                o.normalWS    = ni.normalWS;
                o.tangentWS   = float4(ni.tangentWS, input.tangentOS.w);
                o.viewDirWS   = GetWorldSpaceNormalizeViewDir(pi.positionWS);
                o.shadowCoord = TransformWorldToShadowCoord(pi.positionWS);
                o.screenPos   = ComputeScreenPos(pi.positionCS);
                o.fogFactor   = ComputeFogFactor(pi.positionCS.z);
                o.uv          = input.uv;

                OUTPUT_LIGHTMAP_UV(input.lightmapUV, unity_LightmapST, o.lightmapUV);
                OUTPUT_SH(o.normalWS, o.vertexSH);
                return o;
            }

            // ════════════════════════════════════════════
            // 片元着色器 — 水体渲染管线：
            //  a) 梯度噪声 → 折射法线
            //  b) 屏幕空间 UV + 法线偏移 → 采样场景颜色
            //  c) 深度差 → 浅水/深水颜色混合
            //  d) 深度阈值 + 泡沫纹理 → 泡沫遮罩
            //  e) 双层滚动法线贴图 → 细节法线
            //  f) URP PBR 光照
            // ════════════════════════════════════════════
            half4 frag(Varyings i, bool isFrontFace : SV_IsFrontFace) : SV_Target
            {
                float3x3 TBN = float3x3(
                    i.tangentWS.xyz,
                    cross(i.normalWS, i.tangentWS.xyz) * (i.tangentWS.w > 0 ? 1 : -1) * GetOddNegativeScale(),
                    i.normalWS);
                if (!isFrontFace) { TBN[1] = -TBN[1]; TBN[2] = -TBN[2]; }

                // (a) 折射噪声 → 切线空间法线
                float2 noiseUV     = i.uv * _Refraction_scale + _Time.y * _Refraction_speed;
                float  noiseVal    = _GradientNoise(noiseUV, 10);
                float3 noiseNormal = _NormalFromHeight(noiseVal, _Refraction_strength * 0.1, i.positionWS, TBN);

                // (b) 折射后的屏幕 UV → 采样场景颜色
                float2 screenUV  = i.screenPos.xy / i.screenPos.w;
                float2 refractUV = clamp(screenUV + noiseNormal.xy, 0, 1);

                // (c) 深度差 → 浅水/深水颜色混合
                float  sceneDepth  = _SceneDepth(refractUV);
                float  depthFactor = smoothstep(_Depth_Eage_1, _Depth_Eage_2, sceneDepth - i.screenPos.w);
                float4 waterColor  = lerp(_Shadow_color, _Deep_color, depthFactor);
                float3 refractBlend = lerp(
                    SAMPLE_TEXTURE2D_X(_CameraOpaqueTexture, sampler_CameraOpaqueTexture, refractUV).rgb,
                    waterColor.rgb, waterColor.a);

                // (d) 泡沫遮罩
                float2 foamUV   = i.uv * _form_scale + _Time.y * 0.01;
                float  foamMask = step(depthFactor,
                    SAMPLE_TEXTURE2D(_Form_Texture, sampler_Form_Texture, foamUV).r);
                float3 baseColor = lerp(refractBlend, _Form_color.rgb, foamMask);

                // (e) 双层法线贴图，按深度混合
                float2 waveOff = _wave_dir * (_wave_speed * _Time.y * 0.02);
                float3 n1 = _NormalFromTex(TEXTURE2D_ARGS(_main_normaolii_texture, sampler_main_normaolii_texture), i.uv * _normal_texture_scale + waveOff, 0.5, 8);
                float3 n2 = _NormalFromTex(TEXTURE2D_ARGS(_Second_normal_texture, sampler_Second_normal_texture), i.uv * _second_normal_scale + waveOff, 0.5, 8);
                float  ns = lerp(0, _normal_strength, depthFactor);
                float3 normalTS = float3((n1 + n2).rg * ns, lerp(1, (n1 + n2).b, saturate(ns)));
                float3 worldNormal = normalize(mul(normalTS, TBN));

                // (f) URP PBR 光照
                InputData id = (InputData)0;
                id.positionWS = i.positionWS;
                id.normalWS = worldNormal;
                id.viewDirectionWS = normalize(i.viewDirWS);
                #if defined(REQUIRES_VERTEX_SHADOW_COORD_INTERPOLATOR)
                id.shadowCoord = i.shadowCoord;
                #else
                id.shadowCoord = float4(0, 0, 0, 0);
                #endif
                id.fogCoord = i.fogFactor;
                id.vertexLighting = 0;
                id.bakedGI = SAMPLE_GI(i.lightmapUV, i.vertexSH, worldNormal);
                id.normalizedScreenSpaceUV = GetNormalizedScreenSpaceUV(i.positionCS);
                id.shadowMask = SAMPLE_SHADOWMASK(i.lightmapUV);
                id.tangentToWorld = TBN;

                SurfaceData sd = (SurfaceData)0;
                sd.albedo = baseColor;
                sd.metallic = _Metallic;
                sd.smoothness = _smoonthness;
                sd.normalTS = normalTS;
                sd.occlusion = 1;
                sd.alpha = 1;

                return UniversalFragmentPBR(id, sd);
            }
            ENDHLSL
        }
    }
    FallBack "Hidden/Shader Graph/FallbackError"
}
