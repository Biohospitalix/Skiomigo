import SceneKit
import SwiftUI

/// Ambiances locales du jeu. Aucune requête météo ni position GPS.
enum SkiSky: String, CaseIterable {
    case clear, evening, snow

    var title: String {
        switch self {
        case .clear: String(localized:"Éclaircies")
        case .evening: String(localized:"Lumière du soir")
        case .snow: String(localized:"Neige")
        }
    }

    var symbol: String {
        switch self {
        case .clear: "cloud.sun.fill"
        case .evening: "sunset.fill"
        case .snow: "cloud.snow.fill"
        }
    }

    // Direction fixe dans le repère du relief. Une même source éclaire
    // les arêtes, le skieur et les fanions tout au long de la descente.
    var direction: MountainPoint {
        self == .evening ? SkiSun.evening : SkiSun.morning
    }

    var haze: UIColor {
        switch self {
        case .clear: UIColor(red:0.73,green:0.855,blue:0.99,alpha:1)
        case .evening: UIColor(red:0.985,green:0.778,blue:0.724,alpha:1)
        case .snow: UIColor(red:0.795,green:0.857,blue:0.935,alpha:1)
        }
    }

    func apply(to scene: SCNScene, rig: SkiScene.Rig) {
        let dusk = self == .evening, storm = self == .snow
        scene.background.contents = haze
        scene.fogColor = haze
        scene.fogStartDistance = storm ? 95 : 185
        scene.fogEndDistance = storm ? 1360 : 22100
        // Air sec d'un jour de beau temps : le voile ne gagne que les lointains.
        scene.fogDensityExponent = storm ? 1 : 1.35
        rig.sun.simdOrientation = simd_quatf(from:MountainPoint(0,0,1),to:direction)
        rig.ridgeSun.simdOrientation = rig.sun.simdOrientation
        rig.ridgeSun.light?.intensity = storm ? 110 : (dusk ? 1120 : 880)
        rig.sun.light?.color = dusk ? UIColor(red:1,green:0.68,blue:0.4,alpha:1) :
            UIColor(red:1,green:0.945,blue:0.824,alpha:1)
        rig.ridgeSun.light?.color = rig.sun.light?.color ?? UIColor.white
        rig.sun.light?.castsShadow = !storm
        rig.sun.light?.shadowColor = UIColor(red:0.14,green:0.22,blue:0.45,alpha:0.69)
        rig.ambient.light?.intensity = storm ? 805 : (dusk ? 585 : 540)
        rig.ambient.light?.color = dusk ? UIColor(red:0.785,green:0.78,blue:1,alpha:1) :
            UIColor(red:0.78,green:0.89,blue:1,alpha:1)
        rig.dome.geometry?.firstMaterial?.setValue(SCNVector3(direction.x,direction.y,direction.z),forKey:"solar")
        rig.dome.geometry?.firstMaterial?.setValue(NSNumber(value:dusk ? 1.0 : (storm ? 2.0 : 0.0)),forKey:"weatherMode")
        rig.flakes.birthRate = storm ? 335 : 0
        if !storm { rig.flakes.reset() }
        rig.appearance = self
    }

    static func install(on rig: SkiScene.Rig, root: SCNNode) {
        let shell = SCNSphere(radius:70)
        shell.segmentCount = 40
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.cullMode = .front
        material.writesToDepthBuffer = false
        material.shaderModifiers = [.fragment: skyShader]
        shell.materials = [material]
        rig.dome.geometry = shell
        rig.dome.renderingOrder = -100
        rig.dome.castsShadow = false
        root.addChildNode(rig.dome)

        let flakes = rig.flakes
        flakes.emitterShape = SCNBox(width:20,height:9,length:21,chamferRadius:0)
        flakes.birthLocation = .volume
        flakes.emittingDirection = SCNVector3(0.26,-1,0.07)
        flakes.spreadingAngle = 14
        flakes.particleLifeSpan = 2.4
        flakes.particleVelocity = 3.2
        flakes.particleImage = UIGraphicsImageRenderer(size:CGSize(width:32,height:32)).image { output in
            let colors = [UIColor.white.cgColor,UIColor.white.withAlphaComponent(0.7).cgColor,
                          UIColor.white.withAlphaComponent(0).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors,locations:[0,0.42,1]) {
                let center = CGPoint(x:16,y:16)
                output.cgContext.drawRadialGradient(gradient,startCenter:center,startRadius:0,
                                                    endCenter:center,endRadius:16,options:[])
            }
        }
        flakes.particleSize = 0.031
        flakes.particleSizeVariation = 0.017
        flakes.particleColor = UIColor.white.withAlphaComponent(0.8)
        flakes.blendMode = .alpha
        flakes.isLocal = false
        rig.shower.addParticleSystem(flakes)
        root.addChildNode(rig.shower)
    }

    // Ciel calculé à partir du rayon de vue. La sphère suit la position
    // de la caméra mais ne reprend jamais sa rotation.
    private static let skyShader = """
    #pragma arguments
    float3 solar;
    float weatherMode;
    #pragma body
    float3 ray = normalize((scn_frame.inverseViewTransform * float4(_surface.position, 0.0)).xyz);
    float h = max(0.0, ray.y);
    float sep = length(ray - solar);
    float dusk = float(weatherMode > 0.5 && weatherMode < 1.5);
    float storm = float(weatherMode > 1.5);
    float3 low = mix(float3(0.85,0.875,0.94),float3(1.0,0.36,0.145),dusk);
    float3 high = mix(float3(0.015,0.196,0.60),float3(0.085,0.065,0.27),dusk);
    float3 sky = mix(low,high,1.0-exp(-h*10.0));
    sky = mix(sky,mix(float3(0.66,0.74,0.86),float3(0.19,0.27,0.39),smoothstep(0.0,0.4,h)),storm);
    float3 gold = mix(float3(1.0,0.79,0.42),float3(1.0,0.44,0.12),dusk);
    sky += (1.0-storm)*gold*(0.24*exp(-6.0*sep)+0.64*exp(-32.0*sep));
    float2 q = ray.xz/(max(ray.y,0.0)+0.085)*1.46 + float2(scn_frame.time*0.024,2.4);
    float noiseValue = 0.0;
    float weight = 0.54;
    for (int j=0; j<4; ++j) {
        float2 cell = floor(q);
        float2 f = fract(q);
        f = f*f*(3.0-2.0*f);
        float4 hash = fract(float4(cell.x,cell.x+1.0,cell.x,cell.x+1.0)*0.1031
                          +float4(cell.y,cell.y,cell.y+1.0,cell.y+1.0)*0.11369);
        hash = fract((hash*hash*34.17+hash)*hash*17.32);
        float2 rows = mix(hash.xz,hash.yw,f.x);
        noiseValue += weight*mix(rows.x,rows.y,f.y);
        weight *= 0.5;
        q = float2(1.69*q.x+1.22*q.y,1.69*q.y-1.22*q.x)+3.7;
    }
    float clouds = smoothstep(0.49-0.24*storm,0.64-0.17*storm,noiseValue);
    clouds *= smoothstep(0.03,0.13,h)*mix(smoothstep(0.03,0.24,sep),1.0,storm);
    float3 cloudShade = mix(float3(0.55,0.69,0.89),float3(0.53,0.29,0.42),dusk);
    float3 cloudLit = mix(float3(1.0,0.98,0.92),float3(1.0,0.62,0.33),dusk);
    float3 cloud = mix(cloudLit,cloudShade,smoothstep(0.55,0.79,noiseValue));
    sky = mix(sky,mix(cloud,float3(0.84,0.86,0.91)-noiseValue*0.5,storm),clouds*0.86);
    sky += (1.0-storm)*float3(1.0,0.93,0.78)*(1.0-smoothstep(0.019,0.021,sep));
    _output.color = float4(sky,1.0);
    """
}

extension SkiSky {
    /// Neige damée : nappes de teinte larges et cristaux qui scintillent près
    /// de la caméra. Tout est ancré au monde et s'efface avant le scintillement de pixels.
    static let groomShader = """
    #pragma body
    float3 p = (scn_frame.inverseViewTransform * float4(_surface.position,1.0)).xyz;
    float range = length(_surface.position);
    float drift = sin(p.x*0.11+1.7*sin(p.z*0.037))*sin(p.z*0.083-1.3*sin(p.x*0.029));
    _surface.diffuse.rgb *= mix(float3(0.945,0.965,0.99),float3(1.015),0.5+0.5*drift);
    float2 cell = floor(p.xz*26.0);
    float2 h = fract(sin(float2(dot(cell,float2(12.99,78.23)),dot(cell,float2(39.35,11.13))))*43758.5);
    float2 inside = fract(p.xz*26.0)-0.25-0.5*h;
    float glint = fract(h.x*9.0+dot(normalize(_surface.position),float3(7.0,11.0,5.0))*2.0);
    float spark = step(0.955,h.y)*smoothstep(0.72,1.0,glint)*(1.0-smoothstep(0.02,0.16,length(inside)));
    _surface.emission.rgb += float3(0.75,0.85,1.0)*spark*(1.0-smoothstep(7.0,26.0,range));
    """

    /// Bosses : neige soufflée sur les crêtes, raclée et bleutée dans les creux.
    static let mogulShader = """
    #pragma body
    float3 p = (scn_frame.inverseViewTransform * float4(_surface.position,1.0)).xyz;
    float range = length(_surface.position);
    float crest = _surface.diffuseTexcoord.x, bumpy = _surface.diffuseTexcoord.y;
    float scraped = (1.0-smoothstep(0.02,0.42,crest))*bumpy;
    float streak = 0.5+0.5*sin(p.x*3.7+2.1*sin(p.z*1.3)+1.7*sin(p.z*3.1));
    float3 tone = mix(float3(1.03),float3(0.52,0.68,0.91),scraped*(0.78+0.22*streak));
    _surface.diffuse.rgb *= mix(tone,float3(0.93),smoothstep(70.0,260.0,range)*0.5);
    float2 q = p.xz+0.4*sin(p.zx*0.9);
    float2 rough = float2(cos(q.x*5.3+1.9*sin(q.y*2.3)),cos(q.y*4.7+1.6*sin(q.x*2.7)))*0.055*(1.0-smoothstep(14.0,50.0,range));
    float3 tilt = (scn_frame.viewTransform * float4(-rough.x,0.0,-rough.y,0.0)).xyz;
    _surface.normal = normalize(_surface.normal+tilt);
    float2 cell = floor(p.xz*26.0);
    float2 h = fract(sin(float2(dot(cell,float2(12.99,78.23)),dot(cell,float2(39.35,11.13))))*43758.5);
    float2 inside = fract(p.xz*26.0)-0.25-0.5*h;
    float glint = fract(h.x*9.0+dot(normalize(_surface.position),float3(7.0,11.0,5.0))*2.0);
    float spark = step(0.95,h.y)*smoothstep(0.72,1.0,glint)*(1.0-smoothstep(0.02,0.16,length(inside)));
    _surface.emission.rgb += float3(0.75,0.85,1.0)*spark*(1.0-scraped)*(1.0-smoothstep(7.0,26.0,range));
    """

    /// Neige profonde : coussins et petites vagues de vent, sans strie de damage.
    static let powderShader = """
    #pragma body
    float3 p = (scn_frame.inverseViewTransform * float4(_surface.position,1.0)).xyz;
    float range = length(_surface.position);
    float2 q = p.xz+0.5*sin(p.zx*0.31);
    float2 bump = float2(cos(q.x*0.9+0.7*sin(q.y*0.43)),cos(q.y*0.74-0.8*sin(q.x*0.37)))*0.17;
    bump += float2(cos(q.x*3.1+1.9*sin(q.y*1.3)),cos(q.y*2.3+1.6*sin(q.x*1.7)))*0.07;
    bump *= 1.0-smoothstep(45.0,160.0,range);
    float3 tilt = (scn_frame.viewTransform * float4(-bump.x,0.0,-bump.y,0.0)).xyz;
    _surface.normal = normalize(_surface.normal+tilt);
    _surface.diffuse.rgb *= mix(float3(0.9,0.94,0.99),float3(1.02),0.5+0.5*clamp((bump.x+bump.y)*3.2,-1.0,1.0));
    float2 cell = floor(p.xz*26.0);
    float2 h = fract(sin(float2(dot(cell,float2(12.99,78.23)),dot(cell,float2(39.35,11.13))))*43758.5);
    float2 inside = fract(p.xz*26.0)-0.25-0.5*h;
    float glint = fract(h.x*9.0+dot(normalize(_surface.position),float3(7.0,11.0,5.0))*2.0);
    float spark = step(0.93,h.y)*smoothstep(0.7,1.0,glint)*(1.0-smoothstep(0.02,0.16,length(inside)));
    _surface.emission.rgb += float3(0.75,0.85,1.0)*spark*(1.0-smoothstep(7.0,26.0,range));
    """

    /// Sapins : teinte propre à chaque bosquet et givre sur les faces hautes.
    static let firShader = """
    #pragma body
    float3 p = (scn_frame.inverseViewTransform * float4(_surface.position,1.0)).xyz;
    float2 stand = floor(p.xz/5.0);
    float shade = fract(sin(dot(stand,float2(12.99,78.23)))*43758.5);
    float needle = 0.5+0.5*sin(p.y*17.0+4.0*sin(p.x*7.0)+4.0*sin(p.z*6.0));
    float near = 1.0-smoothstep(25.0,90.0,length(_surface.position));
    _surface.diffuse.rgb *= (0.72+0.62*shade)*(1.0-0.3*needle*near);
    _surface.diffuse.rgb = mix(_surface.diffuse.rgb,float3(0.72,0.82,0.93),0.03+0.08*shade);
    """

    static let snowShader = """
    #pragma arguments
    float3 cliff;
    #pragma body
    float3 n = normalize((scn_frame.inverseViewTransform * float4(_surface.normal,0.0)).xyz);
    float3 p = (scn_frame.inverseViewTransform * float4(_surface.position,1.0)).xyz;
    // Érosion ancrée au terrain. Les octaves sous le pixel s'effacent au loin.
    float2 q = p.xz*0.015 + p.y*float2(0.004,-0.002);
    float footprint = max(length(dfdx(q)),length(dfdy(q)));
    float relief = 0.0, fissure = 0.0, amplitude = 0.55;
    for (int j=0; j<5; ++j) {
        float2 cell = floor(q), f = fract(q);
        f = f*f*(3.0-2.0*f);
        float4 h = fract(float4(cell.x,cell.x+1.0,cell.x,cell.x+1.0)*0.1031
                       +float4(cell.y,cell.y,cell.y+1.0,cell.y+1.0)*0.11369);
        h = fract((h*h*34.17+h)*h*17.32);
        float2 rows = mix(h.xz,h.yw,f.x);
        float v = mix(rows.x,rows.y,f.y)-0.5;
        float w = amplitude*(1.0-smoothstep(0.26,0.94,footprint));
        relief += w*v;
        fissure += w*(0.39-abs(v)*2.0);
        q = float2(1.71*q.x+1.16*q.y,1.71*q.y-1.16*q.x)+v*0.68+3.7;
        amplitude *= 0.57;
        footprint *= 2.07;
    }
    float slope = 1.0-abs(n.y);
    float rugged = smoothstep(0.016,0.13,slope);
    float strata = sin(p.y*0.38 + p.x*0.074 + 13.0*relief)*0.019;
    float stone = smoothstep(0.115,0.295,slope+rugged*(relief*0.32+fissure*0.23+strata));
    float3 ice = mix(float3(0.95,0.972,1.0),float3(0.57,0.72,0.94),smoothstep(0.02,0.31,slope));
    ice *= 1.0-rugged*(fissure*0.41+relief*0.23);
    float3 rock = cliff*(1.0-0.85*fissure+0.4*relief)+strata;
    float ledge = 0.0;
    float wall = smoothstep(0.16,0.42,slope);
    if (wall > 0.0) {
        // Parois : barres horizontales et couloirs, lus dans le plan de la face.
        float2 face = n.xz*n.xz;
        face /= max(0.0001,face.x+face.y);
        float crack = 0.0, size = 0.5;
        float2 along = float2(p.z,p.x)*0.021;
        float high = p.y*0.0085;
        float pace = max(length(float2(dfdx(p.y),dfdy(p.y))),length(dfdx(p.xz))+length(dfdy(p.xz)));
        for (int j=0; j<3; ++j) {
            float2 rows;
            for (int k=0; k<2; ++k) {
                float2 u = float2(k == 0 ? along.x : along.y,high+3.1*float(k));
                float2 c = floor(u), f = fract(u);
                f = f*f*(3.0-2.0*f);
                float4 h = fract(sin(float4(c.x,c.x+1.0,c.x,c.x+1.0)*12.99+float4(c.y,c.y,c.y+1.0,c.y+1.0)*78.23)*43758.5);
                float2 m = mix(h.xz,h.yw,f.x);
                rows[k] = mix(m.x,m.y,f.y)-0.5;
            }
            crack += size*(rows.x*face.x+rows.y*face.y)*(1.0-smoothstep(12.0,45.0,pace*pow(2.3,float(j))*0.5));
            along = along*2.3+5.2; high = high*2.3+1.7; size *= 0.62;
        }
        // Bancs d'épaisseur inégale, interrompus par les couloirs.
        float level = (p.y+70.0*crack+16.0*relief)*0.019, bars = 0.0;
        for (int j=0; j<2; ++j) {
            float c = floor(level), f = fract(level);
            float2 h = fract(sin(float2(c,c+1.0)*127.1)*43758.5);
            bars += (j == 0 ? 1.2 : 0.8)*(mix(h.x,h.y,f*f*(3.0-2.0*f))-0.5);
            level = level*3.1+9.0;
        }
        bars *= (1.0-smoothstep(8.0,30.0,pace))*smoothstep(-0.35,0.25,crack+0.1);
        rock *= mix(1.0,1.0+0.95*crack+0.26*bars,wall);
        // La neige tient sur les vires, moins sur les murs verticaux.
        ledge = smoothstep(0.22,0.62,bars*0.55+crack*0.9)*wall*(1.0-smoothstep(0.45,0.72,slope));
    }
    // Couleurs du sol réel : forêt, sol nu et eau par sommet, ville et glacier en UV.
    float3 soil = _surface.diffuse.rgb;
    float2 land = _surface.diffuseTexcoord;
    float away = length(_surface.position);
    stone *= 1.0-0.85*land.y;
    float3 color = mix(ice,rock,stone*0.93*(1.0-0.8*ledge));
    // Vallées basses : prés d'hiver, la neige ne reste que par plaques.
    float bare = smoothstep(0.25,0.75,soil.g+0.55*relief)*(1.0-0.7*stone);
    color = mix(color,float3(0.27,0.29,0.17)*(1.0+0.9*relief),bare*0.85);
    // Villes : toits et rues mêlés à la neige.
    float2 lot = floor(p.xz/19.0);
    float roof = fract(sin(dot(lot,float2(12.99,78.23)))*43758.5);
    float plot = max(length(dfdx(p.xz)),length(dfdy(p.xz)))/19.0;
    roof = mix(roof,0.5,smoothstep(0.3,1.0,plot));
    color = mix(color,mix(float3(0.25,0.22,0.21),float3(0.78,0.78,0.8),roof),0.62*land.x);
    color = mix(color,float3(0.075,0.16,0.25),smoothstep(0.35,0.65,soil.b));
    // Versants boisés : une cime par maille, sombre et poudrée de neige, avec
    // l'ombre entre les arbres. Près de la caméra, les vrais sapins sont dessinés.
    if (soil.r > 0.01) {
        float2 g = float2(p.x+0.35*p.y,p.z-0.35*p.y)/8.5;
        float mesh = max(length(dfdx(g)),length(dfdy(g)));
        float2 id = floor(g);
        float2 h = fract(sin(float2(dot(id,float2(12.99,78.23)),dot(id,float2(39.35,11.13))))*43758.5);
        float crown = 1.0-smoothstep(0.1,0.62,length(fract(g)-0.3-0.4*h));
        float detail = 1.0-smoothstep(0.35,1.2,mesh);
        float tone = mix(0.45,crown*(0.55+0.6*h.x),detail);
        float frost = detail*smoothstep(0.75,1.0,crown)*step(0.45,h.y);
        float dense = smoothstep(0.24,0.62,soil.r+relief*0.75+0.2*(h.y-0.5)*detail)*(1.0-0.7*stone);
        float3 fir = mix(float3(0.012,0.035,0.045),float3(0.05,0.105,0.09),tone)*(1.0+0.5*relief);
        fir = mix(fir,float3(0.5,0.58,0.66),0.03+0.26*frost*(1.0-bare));
        color = mix(color,fir,dense*mix(0.3,0.96,smoothstep(70.0,380.0,away)));
    }
    _surface.diffuse.rgb = color;
    """
}
