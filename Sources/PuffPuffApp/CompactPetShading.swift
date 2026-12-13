/// Fixed studio response for the approved material. Calibrated on the original renderer's
/// neutral front/left poses. As the real textured 3D mesh turns, lighting is recomputed
/// from its view-space normal: this contains no pose images or painted-on expressions.
/// The original general-purpose PBR renderer remains available for future dynamic lights.
enum CompactPetShading {
    static let studio = """
        #pragma body
        float3 n=normalize(_surface.normal);
        float3 c = clamp(_surface.diffuse.rgb, 0.0, 1.0);
        float3 albedo=select(1.055*pow(c,float3(1.0/2.4))-0.055,12.92*c,c<=0.0031308);
        float3 result=float3(0);
        result += (1.0) * (float3(0.3208964,0.3070029,0.2954457) + albedo * (float3(0.4257827,-0.0657856,0.0045350) + albedo * float3(-0.1260074,0.5201687,0.4402395)));
        result += (n.x) * (float3(-0.1296299,-0.1426235,-0.1418804) + albedo * (float3(0.2909894,0.5417574,0.6439603) + albedo * float3(-0.2175543,-0.4882006,-0.6706476)));
        result += (n.y) * (float3(0.0538261,0.0102470,-0.0329082) + albedo * (float3(-0.0373846,0.2046477,0.2623527) + albedo * float3(0.1810115,-0.0275503,-0.0656569)));
        result += (n.z) * (float3(-0.5676778,-0.5442420,-0.5198305) + albedo * (float3(0.4553080,1.0669556,0.6291774) + albedo * float3(0.3008785,-0.4803193,0.0992225)));
        result += (n.x*n.y) * (float3(0.0308038,0.0190639,0.0266465) + albedo * (float3(-0.5161122,-0.4037968,-0.5509264) + albedo * float3(0.4146192,0.3444821,0.5525248)));
        result += (n.y*n.z) * (float3(-0.1795678,-0.1048251,-0.0723964) + albedo * (float3(0.7912726,0.0861936,-0.0859871) + albedo * float3(-1.0018818,-0.2892684,-0.0787774)));
        result += (n.x*n.z) * (float3(0.1004403,0.0972859,0.0788131) + albedo * (float3(-0.5832756,-0.9387315,-1.1113887) + albedo * float3(0.3881048,0.8290318,1.1550366)));
        result += (n.x*n.x-n.y*n.y) * (float3(0.0818236,0.0630037,0.0422444) + albedo * (float3(-0.2606101,-0.1282309,0.0428513) + albedo * float3(0.2610382,0.1447557,-0.0540731)));
        result += (3.0*n.z*n.z-1.0) * (float3(0.1265322,0.1083379,0.0937790) + albedo * (float3(-0.0961774,-0.1866222,-0.0873562) + albedo * float3(-0.0752673,0.0738339,-0.0466927)));
        result += (max(0.0,dot(n,normalize(float3(0.35,0.5,0.65))))) * (float3(0.1276822,0.1732608,0.2070340) + albedo * (float3(0.7315652,0.6880683,0.8178521) + albedo * float3(-0.4600800,-0.5325554,-0.7782236)));
        result=clamp(result, 0.0, 1.0);
        _output.color.rgb=select(pow((result+0.055)/1.055,float3(2.4)),result/12.92,result<=0.04045);
        """
}
