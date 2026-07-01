Shader "Custom/URP_PBR_Water_Final"
{
    Properties
    {
        _BaseColor ("水颜色", Color) = (0.1,0.3,0.5,1)
        _BaseMap ("基础纹理", 2D) = "white" {}
        
        _NormalMap ("法线贴图", 2D) = "bump" {}
        _NormalStrength ("法线强度", Range(0,3)) = 1.5
        
        _Smoothness ("光滑度", Range(0,1)) = 0.9
        _Metallic ("金属度", Range(0,1)) = 0.1
        
        _FlowSpeed ("流动速度", Float) = 1.5
        _WaveScale ("波浪缩放", Float) = 12
        _WaveHeight ("波浪高度", Range(0,0.3)) = 0.1
        
        _FoamColor ("泡沫颜色", Color) = (1,1,1,1)
        _FoamThreshold ("泡沫强度", Range(0,2)) = 0.6
    }

    SubShader
    {
        Tags
        {
            "RenderType"="Opaque"
            "Queue"="Geometry"
            "RenderPipeline"="UniversalPipeline"
        }

        Pass
        {
            HLSLPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

            CBUFFER_START(UnityPerMaterial)
            sampler2D _BaseMap; float4 _BaseMap_ST;
            sampler2D _NormalMap; float4 _NormalMap_ST;
            float4 _BaseColor;
            float _NormalStrength;
            float _Smoothness;
            float _Metallic;
            float _FlowSpeed;
            float _WaveScale;
            float _WaveHeight;
            float4 _FoamColor;
            float _FoamThreshold;
            CBUFFER_END

            struct Attributes
            {
                float4 positionOS : POSITION;
                float2 uv : TEXCOORD0;
                float3 normalOS : NORMAL;
                float4 tangentOS : TANGENT;
            };

            struct Varyings
            {
                float4 positionHCS : SV_POSITION;
                float2 uv : TEXCOORD0;
                float3 positionWS : TEXCOORD1;
                float3x3 TBN : TEXCOORD2;
            };

            float noise(float2 p)
            {
                return frac(sin(dot(p, float2(12.9898, 78.233))) * 43758.5453);
            }

            float smoothNoise(float2 p)
            {
                float2 f = frac(p);
                f = f * f * (3.0 - 2.0 * f);
                float2 i = floor(p);
                float a = noise(i);
                float b = noise(i + float2(1,0));
                float c = noise(i + float2(0,1));
                float d = noise(i + float2(1,1));
                return lerp(lerp(a,b,f.x), lerp(c,d,f.x), f.y);
            }

            Varyings vert(Attributes input)
            {
                Varyings output;
                float time = _Time.y * _FlowSpeed;
                float2 uv = input.uv * _WaveScale;
                float wave = (smoothNoise(uv + time) + smoothNoise(uv*1.5 - time*0.7)) * 0.5;
                input.positionOS.y += wave * _WaveHeight;

                output.positionHCS = TransformObjectToHClip(input.positionOS.xyz);
                output.positionWS = TransformObjectToWorld(input.positionOS.xyz);
                output.uv = TRANSFORM_TEX(input.uv, _BaseMap);

                float3 n = TransformObjectToWorldNormal(input.normalOS);
                float3 t = TransformObjectToWorldDir(input.tangentOS.xyz);
                float3 b = cross(n, t) * input.tangentOS.w;
                output.TBN = float3x3(t,b,n);
                return output;
            }

            half4 frag(Varyings input) : SV_Target
            {
                float time = _Time.y * _FlowSpeed;
                float2 uv1 = input.uv + time*0.05;
                float2 uv2 = input.uv - time*0.03;

                float3 n1 = UnpackNormal(tex2D(_NormalMap, uv1));
                float3 n2 = UnpackNormal(tex2D(_NormalMap, uv2));
                float3 nTS = normalize(n1 + n2);
                nTS.xy *= _NormalStrength;
                float3 N = normalize(mul(nTS, input.TBN));

                Light light = GetMainLight();
                float3 L = normalize(light.direction);
                float3 V = normalize(GetWorldSpaceViewDir(input.positionWS));
                float3 H = normalize(L+V);

                float3 albedo = tex2D(_BaseMap, input.uv).rgb * _BaseColor.rgb;
                float foam = smoothNoise(input.uv * _WaveScale + time);
                foam = smoothstep(0.5,1,foam) * _FoamThreshold;
                albedo = lerp(albedo, _FoamColor.rgb, foam);

                half ndl = saturate(dot(N,L));
                half ndh = saturate(dot(N,H));
                half spec = pow(ndh, _Smoothness * 100) * _Metallic;
                half3 col = albedo * light.color * ndl + spec;

                return half4(col, 1);
            }
            ENDHLSL
        }

        Pass
        {
            Tags { "LightMode"="ShadowCaster" }
            HLSLPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            struct Attributes { float4 positionOS : POSITION; };
            struct Varyings { float4 positionHCS : SV_POSITION; };
            Varyings vert(Attributes input)
            {
                Varyings output;
                output.positionHCS = TransformObjectToHClip(input.positionOS.xyz);
                return output;
            }
            half4 frag(Varyings input) : SV_Target { return 0; }
            ENDHLSL
        }
    }
}