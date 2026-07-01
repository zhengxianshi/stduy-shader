Shader "Unlit/Toon grass"
{
    Properties
    {
        [MainTexture][NoScaleOffset] _mainTexture ("mainTexture", 2D) = "white" {}
        _FarColor ("FarColor", Color) = (0, 0, 0, 0)
        _NearFarRange ("NearFarRange", Vector) = (10, 25, 0, 0)
        _NearColor ("NearColor", Color) = (0, 0, 0, 0)
        _Heightblend ("Heightblend", Float) = 0
        _BottonColor ("BottonColor", Color) = (0.9339623, 0.8171628, 0.383277, 0)
        _windSpeed ("windSpeed", Float) = 1
        _wind_Power ("wind Power", Float) = 1
        [NoScaleOffset] _wind_Texture ("wind Texture", 2D) = "white" {}
        _windNoiceScale ("windNoiceScale", Vector) = (10, 20, 0, 0)
        _windNoiseSpeed ("windNoiseSpeed", Range(-10, 10)) = 1
        _windNoiseConstrast ("windNoiseConstrast", Vector) = (0, 0.33, 0, 0)
        _windHeight ("windHeight", Float) = 0
        _AlphaCutoff ("Alpha Cutoff", Range(0, 1)) = 0.5
        _ShadowStrength ("Shadow Strength", Range(0, 1)) = 0.5
    }

    SubShader
    {
        Tags
        {
            "RenderPipeline" = "UniversalPipeline"
            "RenderType" = "Opaque"
            "UniversalMaterialType" = "Lit"
            "Queue" = "AlphaTest"
            "DisableBatching" = "LODFading"
        }

        // ═══════════════════════════════════════════════════════════════
        // 所有 Pass 共享的基础设施
        // ═══════════════════════════════════════════════════════════════
        HLSLINCLUDE
        #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
        #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"
        #include "Packages/com.unity.render-pipelines.core/ShaderLibrary/CommonMaterial.hlsl"
        #if defined(LOD_FADE_CROSSFADE)
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/LODCrossFade.hlsl"
        #endif

        TEXTURE2D(_mainTexture);  SAMPLER(sampler_mainTexture);
        TEXTURE2D(_wind_Texture); SAMPLER(sampler_wind_Texture);

        float4 _mainTexture_ST;          // 主贴图 Tiling/Offset
        float4 _windNoiceScale;          // 风噪点图的世界空间缩放 (xz)
        float4 _windNoiseConstrast;      // 风噪点图的 smoothstep 阈值 (min, max)
        float  _windSpeed;               // 梯度噪声风速
        float  _wind_Power;              // 梯度噪声强度
        float  _windNoiseSpeed;          // 风贴图滚动速度
        float  _windHeight;              // 风贴图对顶点偏移的强度
        float  _AlphaCutoff;             // Alpha 裁剪阈值

        struct Attributes
        {
            float4 positionOS : POSITION;
            float3 normalOS   : NORMAL;
            float2 uv0        : TEXCOORD0;
            UNITY_VERTEX_INPUT_INSTANCE_ID
        };

        // ── 风动系统 ──────────────────────────────────────────────────
        // 流程：hash2 → gradientNoise（值噪声）→ windDisplacement（叠加贴图）→ 顶点偏移

        // 经典哈希：输入 2D 坐标，输出伪随机 0~1 值
        float2 hash2(float2 p)
        {
            p = float2(dot(p, float2(127.1, 311.7)), dot(p, float2(269.5, 183.3)));
            return frac(sin(p) * 43758.5453);
        }

        // 梯度（值）噪声：在四个格点间做平滑插值
        float gradientNoise(float2 p)
        {
            float2 i = floor(p); float2 f = frac(p); float2 u = f * f * (3.0 - 2.0 * f);
            return lerp(
                lerp(dot(hash2(i + float2(0,0)), f - float2(0,0)),
                     dot(hash2(i + float2(1,0)), f - float2(1,0)), u.x),
                lerp(dot(hash2(i + float2(0,1)), f - float2(0,1)),
                     dot(hash2(i + float2(1,1)), f - float2(1,1)), u.x), u.y);
        }

        // 风动偏移量（OS 空间）：梯度噪声 × 强度 + 风贴图 × 高度
        float3 windDisplacement(float3 positionWS, float2 uv0)
        {
            // 第一层：基于 UV 的梯度噪声，随时间向右滚动
            float  noise = gradientNoise((uv0 + float2(_Time.y * _windSpeed, 0.0)) * 5.0) * _wind_Power;
            // 第二层：基于世界坐标的风向贴图，随时间滚动
            float2 wUV   = positionWS.xz / _windNoiceScale.xy + (_Time.y / 20.0) * _windNoiseSpeed;
            float  wR    = SAMPLE_TEXTURE2D_LOD(_wind_Texture, sampler_wind_Texture, wUV, 0).r;
            float  wMask = smoothstep(_windNoiseConstrast.x, _windNoiseConstrast.y, wR) * (-_windHeight);
            // 只在 XZ 平面偏移（不改变高度）
            return float3(1.0, 0.0, 1.0) * (noise + wMask);
        }

        // 便捷封装：输入 OS 坐标，返回风动后的 OS 坐标
        float3 WindAnimateOS(float3 positionOS, float2 uv0)
        {
            return positionOS + windDisplacement(TransformObjectToWorld(positionOS), uv0);
        }

        // Alpha 裁剪 + LOD 淡入淡出（非 Forward Pass 的 fragment 共用）
        void AlphaClipLOD(half alpha, float4 positionCS)
        {
            clip(alpha - _AlphaCutoff);
            #ifdef LOD_FADE_CROSSFADE
                LODFadeCrossFade(positionCS);
            #endif
        }
        ENDHLSL

        // ═══════════════════════════════════════════════════════════════
        // Pass 1：Forward 渲染（主要颜色 Pass）
        // 颜色计算流程：
        //   1. 根据相机距离 lerp FarColor → NearColor
        //   2. 叠加风贴图颜色
        //   3. 根据顶点世界高度 lerp BottonColor → 上面的结果
        //   4. 乘主光源阴影
        // ═══════════════════════════════════════════════════════════════
        Pass
        {
            Name "Universal Forward"
            Tags { "LightMode" = "UniversalForward" }

            Cull Off
            ZWrite On
            ZTest LEqual

            HLSLPROGRAM
            #pragma target 3.0
            #pragma vertex vert
            #pragma fragment frag
            #pragma multi_compile_instancing
            #pragma instancing_options renderinglayer
            #pragma multi_compile _ DOTS_INSTANCING_ON
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
            #pragma multi_compile _ _SHADOWS_SOFT
            #pragma multi_compile _ LOD_FADE_CROSSFADE

            float4 _FarColor;        // 远处颜色
            float4 _NearColor;       // 近处颜色
            float4 _NearFarRange;    // (近阈值, 远阈值)
            float4 _BottonColor;     // 草根部颜色
            float  _Heightblend;     // 高度混合的边界值
            float  _ShadowStrength;  // 阴影强度（0=不接收阴影, 1=完全接收）

            struct Varyings
            {
                float4 positionCS  : SV_POSITION;
                float2 uv0         : TEXCOORD0;
                float3 positionWS  : TEXCOORD1;   // 世界空间坐标（用于距离/高度计算）
                float3 normalWS    : TEXCOORD2;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            Varyings vert(Attributes input)
            {
                Varyings output;
                UNITY_SETUP_INSTANCE_ID(input);
                UNITY_TRANSFER_INSTANCE_ID(input, output);

                float3 newPosOS = WindAnimateOS(input.positionOS.xyz, input.uv0);
                VertexPositionInputs posInputs = GetVertexPositionInputs(newPosOS);
                output.positionCS = posInputs.positionCS;
                output.positionWS = posInputs.positionWS;
                output.normalWS   = TransformObjectToWorldNormal(input.normalOS);
                output.uv0        = TRANSFORM_TEX(input.uv0, _mainTexture);
                return output;
            }

            half4 frag(Varyings input) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(input);

                half4 texCol = SAMPLE_TEXTURE2D(_mainTexture, sampler_mainTexture, input.uv0);
                clip(texCol.a - _AlphaCutoff);

                // ① 相机距离 → 远近色混合
                float dist   = distance(input.positionWS, _WorldSpaceCameraPos);
                float depthT = 1.0 - smoothstep(_NearFarRange.x, _NearFarRange.y, dist);
                half4 nearFar = lerp(_FarColor, _NearColor, depthT);

                // ② 风贴图采样 → 作为颜色叠加层
                float2 windUV = input.positionWS.xz / _windNoiceScale.xy + (_Time.y / 20.0) * _windNoiseSpeed;
                half4 wind    = smoothstep(_windNoiseConstrast.x, _windNoiseConstrast.y,
                                  SAMPLE_TEXTURE2D(_wind_Texture, sampler_wind_Texture, windUV));

                // ③ 高度混合：提取物体矩阵 Y 列的模长作为缩放因子，使 Heightblend 不受物体缩放影响
                float scaleY = length(float3(
                    GetObjectToWorldMatrix()[0][1],
                    GetObjectToWorldMatrix()[1][1],
                    GetObjectToWorldMatrix()[2][1]));
                float heightEdge = _Heightblend / max(scaleY, 0.001);
                float heightT    = smoothstep(0.0, heightEdge, input.positionWS.y);

                // ④ 组合公式：nearFar 和 wind 相加后取饱和，乘高度因子，在 BottonColor 和 nearFar 间 lerp
                half3 emissive = lerp(_BottonColor, nearFar, saturate(nearFar + wind) * heightT).rgb;

                // ⑤ 主光源阴影
                float4 shadowCoord = TransformWorldToShadowCoord(input.positionWS);
                Light  mainLight   = GetMainLight(shadowCoord);
                half   shadow      = lerp(1.0, mainLight.shadowAttenuation, _ShadowStrength);

                return half4(emissive * shadow, texCol.a);
            }
            ENDHLSL
        }

        // ═══════════════════════════════════════════════════════════════
        // Pass 2：阴影投射（Shadow Map 写入）
        // 同样应用风动，否则草的阴影位置与渲染位置不一致
        // ═══════════════════════════════════════════════════════════════
        Pass
        {
            Name "ShadowCaster"
            Tags { "LightMode" = "ShadowCaster" }

            ZWrite On
            ZTest LEqual
            ColorMask 0

            HLSLPROGRAM
            #pragma target 3.0
            #pragma vertex vertShadow
            #pragma fragment fragShadow
            #pragma multi_compile_shadowcaster
            #pragma multi_compile_instancing
            #pragma instancing_options renderinglayer
            #pragma multi_compile _ DOTS_INSTANCING_ON
            #pragma multi_compile_fragment _ LOD_FADE_CROSSFADE

            float3 _LightDirection;   // 方向光方向（引擎自动注入）
            float3 _LightPosition;    // 点光源位置（引擎自动注入）

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float2 uv0        : TEXCOORD0;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            Varyings vertShadow(Attributes input)
            {
                Varyings output;
                UNITY_SETUP_INSTANCE_ID(input);
                UNITY_TRANSFER_INSTANCE_ID(input, output);

                // 风动后的世界坐标 → 用于 Shadow Bias 计算
                float3 newPosOS   = WindAnimateOS(input.positionOS.xyz, input.uv0);
                float3 animatedWS = TransformObjectToWorld(newPosOS);
                float3 normalWS   = TransformObjectToWorldNormal(input.normalOS);

                // 根据光源类型选择光线方向
                #if _CASTING_PUNCTUAL_LIGHT_SHADOW
                    float3 lightDir = normalize(_LightPosition - animatedWS);
                #else
                    float3 lightDir = _LightDirection;
                #endif

                // 应用深度偏移后变换到裁剪空间
                float4 cs = TransformWorldToHClip(ApplyShadowBias(animatedWS, normalWS, lightDir));
                #if UNITY_REVERSED_Z
                    cs.z = min(cs.z, UNITY_NEAR_CLIP_VALUE);
                #else
                    cs.z = max(cs.z, UNITY_NEAR_CLIP_VALUE);
                #endif
                output.positionCS = cs;
                output.uv0 = TRANSFORM_TEX(input.uv0, _mainTexture);
                return output;
            }

            half4 fragShadow(Varyings input) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(input);
                half a = SAMPLE_TEXTURE2D(_mainTexture, sampler_mainTexture, input.uv0).a;
                AlphaClipLOD(a, input.positionCS);
                return 0;
            }
            ENDHLSL
        }

        // ═══════════════════════════════════════════════════════════════
        // Pass 3：深度预写（Depth Prepass）
        // 管线在执行 Forward 前先跑此 Pass，减少 Overdraw
        // ═══════════════════════════════════════════════════════════════
        Pass
        {
            Name "DepthOnly"
            Tags { "LightMode" = "DepthOnly" }

            ZWrite On
            ColorMask R

            HLSLPROGRAM
            #pragma target 3.0
            #pragma vertex vertDepth
            #pragma fragment fragDepth
            #pragma multi_compile_instancing
            #pragma instancing_options renderinglayer
            #pragma multi_compile _ DOTS_INSTANCING_ON
            #pragma multi_compile_fragment _ LOD_FADE_CROSSFADE

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float2 uv0        : TEXCOORD0;
            };

            Varyings vertDepth(Attributes input)
            {
                Varyings output;
                UNITY_SETUP_INSTANCE_ID(input);

                float3 newPosOS = WindAnimateOS(input.positionOS.xyz, input.uv0);
                output.positionCS = TransformObjectToHClip(newPosOS);
                output.uv0        = TRANSFORM_TEX(input.uv0, _mainTexture);
                return output;
            }

            half4 fragDepth(Varyings input) : SV_Target
            {
                half a = SAMPLE_TEXTURE2D(_mainTexture, sampler_mainTexture, input.uv0).a;
                AlphaClipLOD(a, input.positionCS);
                return 0;
            }
            ENDHLSL
        }

        // ═══════════════════════════════════════════════════════════════
        // Pass 4：深度法线（用于 SSAO、屏幕空间反射等后处理）
        // ═══════════════════════════════════════════════════════════════
        Pass
        {
            Name "DepthNormals"
            Tags { "LightMode" = "DepthNormals" }

            ZWrite On
            ZTest LEqual

            HLSLPROGRAM
            #pragma target 3.0
            #pragma vertex vertDepthNormals
            #pragma fragment fragDepthNormals
            #pragma multi_compile_instancing
            #pragma instancing_options renderinglayer
            #pragma multi_compile _ DOTS_INSTANCING_ON
            #pragma multi_compile_fragment _ LOD_FADE_CROSSFADE

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float2 uv0        : TEXCOORD0;
                float3 normalWS   : TEXCOORD1;
            };

            Varyings vertDepthNormals(Attributes input)
            {
                Varyings output;
                UNITY_SETUP_INSTANCE_ID(input);

                float3 newPosOS = WindAnimateOS(input.positionOS.xyz, input.uv0);
                output.positionCS = TransformObjectToHClip(newPosOS);
                output.normalWS   = TransformObjectToWorldNormal(input.normalOS);
                output.uv0        = TRANSFORM_TEX(input.uv0, _mainTexture);
                return output;
            }

            half4 fragDepthNormals(Varyings input) : SV_Target
            {
                half a = SAMPLE_TEXTURE2D(_mainTexture, sampler_mainTexture, input.uv0).a;
                AlphaClipLOD(a, input.positionCS);
                // 编码世界空间法线到 0~1 范围
                return half4(NormalizeNormalPerPixel(input.normalWS), 0.0);
            }
            ENDHLSL
        }
    }

    Fallback Off
}
