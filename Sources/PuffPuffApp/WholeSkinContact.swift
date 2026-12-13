import Foundation
import simd

/// One compact-support field in authored coordinates, shared by both material islands.
struct SkinContactFrame: Equatable {
    var center: SIMD3<Float>
    var depth: Float
    static let rest = Self(center:.zero,depth:0)
    static let radius: Float = 0.245
    static let amplitude: Float = 0.073
    static let maxDisplacement: Float = 0.076
    var active: Bool { abs(depth)>0.00001 }
    var axis: SIMD3<Float> {
        let v=(center-SIMD3<Float>(-0.018,-0.008,0.004))*SIMD3<Float>(0.91,1.10,1.04)
        return v/sqrt(max(1e-8,simd_length_squared(v)))
    }
    func displacement(at p: SIMD3<Float>) -> SIMD3<Float> {
        guard active else{return .zero}
        let q=simd_length_squared(p-center)/(Self.radius*Self.radius)
        guard q<1 else{return .zero}
        let a=1-q
        // Broad shallow raised shoulder and deeply recessed centre; C2 join at the rim.
        let h=Self.amplitude*depth*a*a*a*(3.65*q-1)
        return axis*h
    }
    func overlaps(lo:SIMD3<Float>,hi:SIMD3<Float>)->Bool {
        guard active else{return false}
        let d=simd_max(.zero,simd_max(lo-center,center-hi))
        return simd_length_squared(d)<Self.radius*Self.radius
    }
}

/// Native click-only visual. Does not start a petting session, move the panel or request feedback.
struct SkinPressDynamics {
    private var center = SIMD3<Float>.zero
    private var downAt:Double?
    private var releaseAt:Double?
    private var lastUpdate=0.0
    private var inheritedDepth:Float=0
    var isHeld:Bool { downAt != nil && releaseAt==nil }
    mutating func begin(_ c:SIMD3<Float>,at t:Double) {
        let old=frame(at:t)
        center=c;inheritedDepth=simd_distance(old.center,c)<0.05 ? old.depth:0
        downAt=t;releaseAt=nil;lastUpdate=t
    }
    mutating func move(_ c:SIMD3<Float>,at t:Double) {
        guard isHeld else{return}
        let dt=max(0,t-lastUpdate)
        // A small, bounded low-pass removes triangle-edge chatter during scrubbing.
        center += (c-center)*Float(1-exp(-dt/0.019));lastUpdate=t
    }
    mutating func release(at t:Double) {guard isHeld else{return};releaseAt=t}
    mutating func cancel(){self=Self()}
    func frame(at t:Double)->SkinContactFrame {
        guard let start=downAt,t>=start else{return .rest}
        // If down and up both arrive between display frames, finish the small compression
        // stroke before releasing it. Long holds never lose the dent while stationary.
        let peakTime=0.072
        func ease(_ x:Double)->Float {let u=Float(min(1,max(0,x)));return u*u*(3-2*u)}
        let peak:Float=0.81
        let down=inheritedDepth+(peak-inheritedDepth)*ease((t-start)/peakTime)
        guard let up=releaseAt else{return .init(center:center,depth:down)}
        let age=t-max(up,start+peakTime)
        if age<=0 {return .init(center:center,depth:down)}
        guard age<0.51 else{return .rest}
        let k:Float = age<0.205 ? 1-1.17*ease(age/0.205) : -0.17*(1-ease((age-0.205)/0.305))
        return .init(center:center,depth:peak*k)
    }
}

enum WholeSkinShader {
    static let field = """
        if(abs(puffSkinContact.w)>0.00001) {
            float3 sc=puffSkinContact.xyz;
            float3 sv=(sc-float3(-0.018,-0.008,0.004))*float3(0.91,1.10,1.04);
            float3 sa=sv*rsqrt(max(1e-8,dot(sv,sv)));
            float3 sr=puffSkinRest-sc;
            float sq=dot(sr,sr)/(0.245*0.245);
            if(sq<1.0) {
                float sk=1.0-sq, ss=0.073*puffSkinContact.w;
                float sh=ss*sk*sk*sk*(3.65*sq-1.0);
                float3 sg=ss*sk*sk*(6.65-14.6*sq)*sr*(2.0/(0.245*0.245));
                _geometry.position.xyz+=sa*sh;
                float3 sn=normalize(_geometry.normal);
                _geometry.normal=normalize(sn - sg*(dot(sn,sa)/max(0.20,1.0+dot(sg,sa))));
            }
        }
        """
}
