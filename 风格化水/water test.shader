Shader "Custom/Seascape"
{
    Properties
    {
        _SeaHeight ("Sea Height", Range(0.1, 2)) = 0.6
        _SeaChoppy ("Sea Choppiness", Range(1, 8)) = 4.0
        _SeaSpeed ("Sea Speed", Range(0.1, 3)) = 0.8
        _SeaFreq ("Sea Frequency", Range(0.05, 0.5)) = 0.16
        _SeaBase ("Sea Base Color", Color) = (0.0, 0.09, 0.18, 1)
        _SeaWaterColor ("Sea Water Color", Color) = (0.48, 0.54, 0.36, 1)
        _NumSteps ("Raymarch Steps", Range(8, 48)) = 32
        _MaxDistance ("Max Ray Distance", Range(10, 200)) = 80
    }

    SubShader
    {
        Tags { "RenderType"="Opaque" "RenderPipeline"="UniversalPipeline" "Queue"="Geometry" }
        LOD 400

        Pass
        {
            Name "Forward"
            Tags { "LightMode" = "UniversalForward" }

            Cull Off
            ZWrite On
            ZTest LEqual

            HLSLPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #pragma multi_compile_fog

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            static const float EPSILON = 1e-3;
            #define EPSILON_NRM (0.1 / _ScreenParams.x)
            static const float MIN_NRM_EPS = 0.002;
            static const float MIN_DIST = 0.01;

            CBUFFER_START(UnityPerMaterial)
                float _SeaHeight, _SeaChoppy, _SeaSpeed, _SeaFreq;
                float4 _SeaBase, _SeaWaterColor;
                float _NumSteps, _MaxDistance;
            CBUFFER_END

            static const float2x2 octave_m = float2x2(1.6, 1.2, -1.2, 1.6);

            struct Attributes
            {
                float4 positionOS : POSITION;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float3 positionWS : TEXCOORD0;
                half fogFactor : TEXCOORD1;
                UNITY_VERTEX_OUTPUT_STEREO
            };

            // =============================================
            // Noise
            // =============================================
            float hash(float2 p)
            {
                float h = dot(p, float2(127.1, 311.7));
                return frac(sin(h) * 43758.5453123);
            }

            float noise(float2 p)
            {
                float2 i = floor(p);
                float2 f = frac(p);
                float2 u = f * f * (3.0 - 2.0 * f);
                return -1.0 + 2.0 * lerp(
                    lerp(hash(i + float2(0, 0)), hash(i + float2(1, 0)), u.x),
                    lerp(hash(i + float2(0, 1)), hash(i + float2(1, 1)), u.x),
                    u.y
                );
            }

            // =============================================
            // Lighting
            // =============================================
            float diffuse(float3 n, float3 l, float p)
            {
                return pow(dot(n, l) * 0.4 + 0.6, p);
            }

            float specular(float3 n, float3 l, float3 e, float s)
            {
                float nrm = (s + 8.0) / (PI * 8.0);
                return pow(max(dot(reflect(e, n), l), 0.0), s) * nrm;
            }

            // =============================================
            // Sky
            // =============================================
            float3 getSkyColor(float3 e)
            {
                e.y = (max(e.y, 0.0) * 0.8 + 0.2) * 0.8;
                return float3(pow(1.0 - e.y, 2.0), 1.0 - e.y, 0.6 + (1.0 - e.y) * 0.4) * 1.1;
            }

            // =============================================
            // Sea height field
            // =============================================
            float sea_octave(float2 uv, float choppy)
            {
                uv += noise(uv);
                float2 wv = 1.0 - abs(sin(uv));
                float2 swv = abs(cos(uv));
                wv = lerp(wv, swv, wv);
                return pow(1.0 - pow(wv.x * wv.y, 0.65), choppy);
            }

            float map(float3 p, float seaTime)
            {
                float freq = _SeaFreq;
                float amp = _SeaHeight;
                float choppy = _SeaChoppy;
                float2 uv = p.xz;
                uv.x *= 0.75;

                float d, h = 0.0;
                for (int i = 0; i < 3; i++)
                {
                    d = sea_octave((uv + seaTime) * freq, choppy);
                    d += sea_octave((uv - seaTime) * freq, choppy);
                    h += d * amp;
                    uv = mul(uv, octave_m);
                    freq *= 1.9;
                    amp *= 0.22;
                    choppy = lerp(choppy, 1.0, 0.2);
                }
                return p.y - h;
            }

            float map_detailed(float3 p, float seaTime)
            {
                float freq = _SeaFreq;
                float amp = _SeaHeight;
                float choppy = _SeaChoppy;
                float2 uv = p.xz;
                uv.x *= 0.75;

                float d, h = 0.0;
                for (int i = 0; i < 5; i++)
                {
                    d = sea_octave((uv + seaTime) * freq, choppy);
                    d += sea_octave((uv - seaTime) * freq, choppy);
                    h += d * amp;
                    uv = mul(uv, octave_m);
                    freq *= 1.9;
                    amp *= 0.22;
                    choppy = lerp(choppy, 1.0, 0.2);
                }
                return p.y - h;
            }

            // =============================================
            // Sea color
            // =============================================
            float3 getSeaColor(float3 p, float3 n, float3 l, float3 eye, float3 dist)
            {
                float fresnel = clamp(1.0 - dot(n, -eye), 0.0, 1.0);
                fresnel = min(fresnel * fresnel * fresnel, 0.5);

                float3 reflected = getSkyColor(reflect(eye, n));
                float3 refracted = _SeaBase.rgb + diffuse(n, l, 80.0) * _SeaWaterColor.rgb * 0.12;

                float3 col = lerp(refracted, reflected, fresnel);

                float atten = max(1.0 - dot(dist, dist) * 0.001, 0.0);
                col += _SeaWaterColor.rgb * (p.y - _SeaHeight) * 0.18 * atten;

                col += float3(1, 0.95, 0.8) * specular(n, l, eye, 60.0) * 0.5;

                return col;
            }

            // =============================================
            // Raymarching
            // =============================================
            float3 getNormal(float3 p, float eps, float seaTime)
            {
                float3 n;
                n.y = map_detailed(p, seaTime);
                n.x = map_detailed(float3(p.x + eps, p.y, p.z), seaTime) - n.y;
                n.z = map_detailed(float3(p.x, p.y, p.z + eps), seaTime) - n.y;
                n.y = eps;
                return normalize(n);
            }

            float heightMapTracing(float3 ori, float3 dir, out float3 p, float seaTime)
            {
                float tm = 0.0;
                float tx = _MaxDistance;
                float hx = map(ori + dir * tx, seaTime);

                if (hx > 0.0)
                {
                    p = ori + dir * tx;
                    return tx;
                }

                float hm = map(ori, seaTime);

                // If camera starts inside/under the wave, nudge origin up
                if (hm <= 0.0)
                {
                    float lift = abs(hm) + 0.2;
                    ori.y += lift;
                    hm = map(ori, seaTime);
                    if (hm <= 0.0)
                    {
                        // Still underwater — give up and return a safe far point
                        p = ori + dir * _MaxDistance;
                        return _MaxDistance;
                    }
                }

                int steps = (int)_NumSteps;

                for (int i = 0; i < 48; i++)
                {
                    if (i >= steps) break;
                    float tmid = lerp(tm, tx, hm / (hm - hx + 0.0001));
                    p = ori + dir * tmid;
                    float hmid = map(p, seaTime);

                    if (hmid < 0.0)
                    {
                        tx = tmid;
                        hx = hmid;
                    }
                    else
                    {
                        tm = tmid;
                        hm = hmid;
                    }
                    if (abs(hmid) < EPSILON) break;
                }
                return lerp(tm, tx, hm / (hm - hx + 0.0001));
            }

            // =============================================
            // Vertex Shader
            // =============================================
            Varyings vert(Attributes input)
            {
                Varyings output;
                UNITY_SETUP_INSTANCE_ID(input);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(output);

                float3 worldPos = TransformObjectToWorld(input.positionOS.xyz);
                output.positionCS = TransformWorldToHClip(worldPos);
                output.positionWS = worldPos;
                output.fogFactor = ComputeFogFactor(output.positionCS.z);
                return output;
            }

            // =============================================
            // Fragment Shader
            // =============================================
            half4 frag(Varyings input) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);

                float seaTime = _Time.y * _SeaSpeed;

                float3 ori = _WorldSpaceCameraPos;
                float3 dir = normalize(input.positionWS - ori);

                // Ray pointing upward or near-horizontal → sky
                if (dir.y >= -0.02)
                {
                    half4 sky = half4(getSkyColor(dir), 1.0);
                    sky.rgb = MixFog(sky.rgb, input.fogFactor);
                    return sky;
                }

                // ---- Camera near water surface: push origin up for raymarch ----
                // Shadertoy original always has camera at y=3.5. In Unity the
                // camera can go anywhere, so we offset the ray origin upward when
                // the camera is close to or below the water level.
                float surfaceY = 0.0; // geometric water plane
                float camHeight = ori.y - surfaceY;
                float lift = 0.0;
                if (camHeight < 1.0)
                {
                    lift = 1.0 - camHeight; // ensure virtual origin is at least 1m above water
                    ori.y += lift;
                }

                float3 p;
                float t = heightMapTracing(ori, dir, p, seaTime);
                float3 distVec = p - _WorldSpaceCameraPos; // distance from REAL camera
                float distLen = length(distVec);

                // ---- Near-camera fallback: fade to underwater color ----
                float nearFade = 1.0;
                if (distLen < 0.5)
                {
                    nearFade = saturate(distLen / 0.5);
                    nearFade = nearFade * nearFade; // ease-in
                }

                // Clamp minimums
                distLen = max(distLen, MIN_DIST);
                float eps = max(distLen * distLen * EPSILON_NRM, MIN_NRM_EPS);
                float3 n = getNormal(p, eps, seaTime);

                if (any(isnan(n)) || length(n) < 0.01)
                    n = float3(0, 1, 0);

                float3 light = normalize(float3(0.0, 1.0, 0.8));

                // Sea color with specular
                float3 seaColor = getSeaColor(p, n, light, dir, distVec);

                // Near-camera fallback: simple dark water with SSS
                float3 nearColor = _SeaBase.rgb + _SeaWaterColor.rgb * 0.3;

                seaColor = lerp(nearColor, seaColor, nearFade);

                // Horizon blend (sea ↔ sky)
                float horizon = pow(saturate(-dir.y / 0.05), 0.2);
                float3 color = lerp(getSkyColor(dir), seaColor, horizon);

                // Clamp before tonemap to prevent pow() amplifying garbage
                color = clamp(color, 0.0, 10.0);
                color = pow(color, 0.65);
                color = clamp(color, 0.0, 2.0);

                half4 result = half4(color, 1.0);
                result.rgb = MixFog(result.rgb, input.fogFactor);
                return result;
            }
            ENDHLSL
        }
    }
    FallBack "Diffuse"
}
