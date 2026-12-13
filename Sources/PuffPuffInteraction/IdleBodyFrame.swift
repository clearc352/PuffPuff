// A rendering transform for the independent idle timeline. The egg has its own authoring.
extension ExhaleBodyFrame {
    public init(idlePitch: Double, height: Double, stretch: Double, lateral:Double=0, railLift:Double=0) {
        let s=Float(stretch)
        self.init(axes:[1-s*0.5,1+s,1-s*0.35],pitch:Float(idlePitch),height:Float(height),
                  finWeight:0,finTarget:0,lateral:Float(lateral),railLift:Float(railLift))
    }
    public func underlaying(_ egg:Self,modelScale:Double=1) -> Self {
        // Enlarging the fish mustn't enlarge it into the panel boundary. The same smooth
        // inflation curve draws it back in; at uninflated size its visible location is unchanged.
        let gain=Float(max(0,min(1,1-(modelScale-1)/0.18)))
        var result=egg
        result.lateral=lateral*gain*egg.railRetention
        result.railLift=railLift*gain*egg.railRetention
        // A flip borrows the interrupted idle tilt at its first and last frames. The
        // accepted exhale leaves this weight at zero and retains its original transform.
        if egg.inheritIdleShape > 0 {
            let k=egg.inheritIdleShape
            result.axes += (axes - .one)*k
            result.pitch += pitch*k
            result.height += height*k
        }
        return result
    }
    public func mixingIdle(with v:Self,t:Double) -> Self {
        let k=Float(t)
        return Self(axes:axes+(v.axes-axes)*k,pitch:pitch+(v.pitch-pitch)*k,
                    height:height+(v.height-height)*k,finWeight:0,finTarget:0,
                    lateral:lateral+(v.lateral-lateral)*k,railLift:railLift+(v.railLift-railLift)*k)
    }
    public func fadingIdle(toRest t: Double) -> Self {
        let k=Float(1-t)
        return Self(axes:.one+(axes-SIMD3<Float>.one)*k,pitch:pitch*k,height:height*k,
                    finWeight:0,finTarget:0,lateral:lateral*k,railLift:railLift*k)
    }
}

extension ExhaleBodyFrame {
    /// Keep nose-to-tail length while drawing the round flanks and belly in.
    /// This same root matrix drives both renderers and the live triangle picker.
    package func sighing(tuck: Double, gather: Double, lift: Double) -> Self {
        var result = self
        let squeeze = Float(tuck), inBreath = Float(gather), rebound = Float(lift)
        result.axes *= SIMD3(
            1 - 0.154 * squeeze + 0.022 * inBreath + 0.012 * rebound,
            1 - 0.253 * squeeze + 0.041 * inBreath + 0.023 * rebound,
            1 - 0.009 * squeeze + 0.012 * inBreath
        )
        result.pitch += 0.099 * squeeze - 0.116 * inBreath - 0.053 * rebound
        result.height += -0.012 * squeeze + 0.007 * inBreath + 0.004 * rebound
        return result
    }
}
