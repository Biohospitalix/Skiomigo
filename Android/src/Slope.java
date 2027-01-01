package fr.jgrosjean.skiomigo;

import java.util.*;

/** Parcours du jeu. Portage de SkiCourse, mêmes calculs en double précision. */
final class Slope {
    enum Event {
        FREE("free",47,26,3,2.8/9,.42,30), SLALOM("slalom",25,8,1.5,2./9,.255,16), GIANT("giant",47,26,3,2.8/9,.42,30),
        SUPERG("superg",78,30,5,3.2/9,.42,35), DOWNHILL("downhill",120,34,8,3.7/9,.34,37);
        final String id;
        final double base,wall,bend,half,amplitude,top;
        Event(String id,double base,double wall,double bend,double half,double amplitude,double top){
            this.id=id;this.base=base;this.wall=wall;this.bend=bend;this.half=half;this.amplitude=amplitude;this.top=top;
        }
        static Event of(String id){for(Event e:values())if(e.id.equals(id))return e;return GIANT;}
    }
    /** État de la neige sur toute la descente. */
    enum Snow {
        GROOMED("groomed"), POWDER("powder"), MOGULS("moguls");
        final String id;
        Snow(String id){this.id=id;}
        static Snow of(String id){for(Snow s:values())if(s.id.equals(id))return s;return null;}
    }
    static final class Gate {
        final double distance,offset,half,jump;
        final boolean flagged,open;
        Gate(double distance,double offset,double half,double jump,boolean flagged,boolean open){this.distance=distance;this.offset=offset;this.half=half;this.jump=jump;this.flagged=flagged;this.open=open;}
        double clearance(){return half-.028;}
        /** Du piquet intérieur au bord du fanion, plus la demi-largeur du skieur. */
        double reach(){return half+(flagged?PANEL/9:0)+.025;}
        boolean ramp(){return !Double.isNaN(jump);}
    }
    /** Bosse naturelle lue dans le relief, sur toute la largeur. */
    static final class Bump {
        final double distance,before,after;
        Bump(double distance,double before,double after){this.distance=distance;this.before=before;this.after=after;}
    }
    /** Zone d'appel avant la cassure, et chute relative la plus forte à l'envol. */
    static final double CALL=14, STRONGEST=7, LEVEL=.12, PANEL=.82;
    static final double RAMP=7, RAMP_HEIGHT=.9, RAMP_HALF=.2;
    /** Même arrondi que hypot d'Apple, sqrt(fma(petit,petit,grand²)) : une ligne droite y décide du côté de la première porte. */
    static double hypot(double x,double y){
        double a=Math.max(Math.abs(x),Math.abs(y)),c=Math.min(Math.abs(x),Math.abs(y)),q=a*a,p=c*c;
        double t=134217729*c,high=t-(t-c),low=c-high,error=((high*high-p)+2*high*low)+low*low,sum=q+p;
        return Math.sqrt(sum+((p-(sum-q))+error));
    }
    static double rampHeight(double s){return RAMP_HEIGHT*(s/RAMP)*(s/RAMP);}
    static double rampSlope(double s){return 2*RAMP_HEIGHT*s/(RAMP*RAMP);}

    final double[] track;          // latitude, longitude, altitude
    /** `wild` : piste jamais damée, ni portes ni filets. `powder` : neige profonde choisie ou d'origine. */
    final boolean named,profiled,wild,powder;
    final Snow snow;
    final Moguls moguls;
    final String difficulty;
    final Event event;
    final double[] east,north,altitude,distance;
    final double length,shortest;
    final Gate[] gates;
    final Bump[] bumps;
    final String key;

    private Slope(double[] track,boolean named,String difficulty,boolean profiled,Event event,boolean wild,Snow snow,boolean kickers,double[][] path,int n,double total){
        this.track=track;this.named=named;this.difficulty=difficulty;this.profiled=profiled;this.wild=wild;this.snow=snow;this.event=event;
        powder=snow==Snow.POWDER;
        east=Arrays.copyOf(path[0],n);north=Arrays.copyOf(path[1],n);altitude=Arrays.copyOf(path[2],n);distance=Arrays.copyOf(path[3],n);
        length=total;
        moguls=snow!=Snow.MOGULS?null:new Moguls(total,d->{
            double[] a=interpolate(Math.max(0,d-12)),b=interpolate(Math.min(total,d+12));
            return (a[2]-b[2])/Math.max(1,b[3]-a[3]);
        });
        List<Bump> found=new ArrayList<>();
        for(int i=0;60+i*2.5<total-90;i++){
            double x=60+i*2.5;
            int near=0;
            for(double v:distance)if(Math.abs(v-x-5)<25)near++;
            if(near<8)continue;
            Bump bump=new Bump(x,fall(x-18,x),fall(x+2,x+30));
            double gap=bump.after-bump.before;
            if(!(gap>=.13 && bump.after>=.17 && bump.before>-.05 && fall(x+20,x+50)>bump.before+.08))continue;
            // Une cassure par bosse, la plus nette.
            Bump last=found.isEmpty()?null:found.get(found.size()-1);
            if(last!=null && x-last.distance<150){if(gap>last.after-last.before)found.set(found.size()-1,bump);}
            else found.add(bump);
        }
        bumps=found.toArray(new Bump[0]);
        List<Double> distances=new ArrayList<>();
        Set<Integer> ramps=new HashSet<>();
        double d=0,lastRamp=-110;
        do{
            double[] t=terrain(Math.min(total,d+15)), land=terrain(Math.min(total,d+45));
            double interval=event.base-event.wall*t[0]-event.bend*Math.abs(t[1]);
            boolean free=true;
            for(Bump b:bumps)if(b.distance>d-60 && b.distance<d+interval+110)free=false;
            if(d>45 && d+interval+70<total && d-lastRamp>190 && free && smooth(t) && smooth(land)){
                ramps.add(distances.size());
                lastRamp=d;
                d+=32;
                d+=interval;
            }else{
                d+=interval;
                if(event!=Event.FREE){
                    // Sur un replat, filer droit. Puis retarder un peu la porte pour tourner sur la rupture.
                    double limit=d+Math.max(130,event.base*1.5);
                    while(d<Math.min(limit,total) && terrain(d)[0]<LEVEL)d+=5;
                    double edge=Double.NaN,best=0;
                    for(int i=0;d+i*3.<=Math.min(total,d+interval*.4);i++){
                        double v=rupture(d+i*3.);
                        if(Double.isNaN(edge) || v>best){edge=d+i*3.;best=v;}
                    }
                    if(best>.05)d=edge;
                }
            }
            // Aucune porte pendant le vol ni la réception.
            if(event!=Event.FREE)for(Bump b:bumps)if(d>b.distance-4 && d<b.distance+48){d=b.distance+48;break;}
            distances.add(d);
        }while(d<total-event.base*.41);
        distances.removeIf(v->v>total-event.base*.55);
        if(distances.isEmpty())distances.add(total/2);
        double half=event.half, shortest=total;
        List<Gate> list=new ArrayList<>();
        double side=terrain(distances.get(0))[1]>0?1:-1;
        for(int i=0;i<distances.size();i++){
            double position=distances.get(i);
            double[] t=terrain(position);
            // Sur une pente douce, les portes se rapprochent de l'axe.
            double drive=event==Event.FREE?1:Math.min(1,Math.max(.2,(t[0]-.04)/.10));
            double amplitude=(event.amplitude+.12*t[0])*(1-.31*Math.abs(t[1]))*drive;
            double offset=Math.max(half-.95,Math.min(.95-half,side*amplitude+.14*t[1]*drive));
            // Pas de tremplin taillé dans un champ de bosses.
            if(event==Event.FREE && (!ramps.contains(i) || snow==Snow.MOGULS || !kickers))continue;
            double before=event==Event.FREE?Math.max(0,position-60):list.isEmpty()?0:list.get(list.size()-1).distance;
            shortest=Math.min(shortest,position-before);
            list.add(new Gate(position,offset,half,ramps.contains(i)?before+(position-before)*.42:Double.NaN,event!=Event.SLALOM,event==Event.FREE));
            side=-side;
        }
        gates=list.toArray(new Gate[0]);
        this.shortest=event==Event.FREE?200:shortest;
        long key=0xcbf29ce484222325L;
        for(double v:track)key=(key^Double.doubleToRawLongBits(v))*1099511628211L;
        // La même piste damée ou non ne donne pas des temps comparables.
        if(powder)key=(key^0x706f7564L)*1099511628211L;
        if(snow==Snow.MOGULS)key=(key^0x6d6f6775L)*1099511628211L;
        this.key=event.id+".v5."+Long.toUnsignedString(key,16);
    }

    static Slope of(double[] track,boolean named,String difficulty,boolean profiled,Event wanted,boolean wild){return of(track,named,difficulty,profiled,wanted,wild,null,true);}
    /** `chosen` nul : neige d'origine de la piste. Sans `kickers`, le ski libre n'a aucun tremplin. */
    static Slope of(double[] track,boolean named,String difficulty,boolean profiled,Event wanted,boolean wild,Snow chosen,boolean kickers){
        Snow snow=chosen!=null?chosen:wild?Snow.POWDER:Snow.GROOMED;
        Event event=wild || snow!=Snow.GROOMED?Event.FREE:wanted;
        int count=track.length/3;
        if(count<2)return null;
        double[][] path=new double[4][count];
        path[2][0]=track[2];
        double scale=111320*Math.cos(track[0]*Math.PI/180), total=0;
        int n=1;
        for(int i=1;i<count;i++){
            double x=(track[3*i+1]-track[1])*scale, y=(track[3*i]-track[0])*110540, alt=track[3*i+2];
            double d=hypot(x-path[0][n-1],y-path[1][n-1]);
            if(!Double.isFinite(d) || !named && d>=220 || !Double.isFinite(alt))return null;
            if(d<(named?.1:3))continue;
            total+=d;
            path[0][n]=x;path[1][n]=y;path[2][n]=alt;path[3][n++]=total;
        }
        if(total<(named?.5:45) || !Double.isFinite(track[2]))return null;
        return new Slope(track,named,difficulty,profiled,event,wild,snow,kickers,path,n,total);
    }
    Slope staged(Event event){return staged(event,null);}
    Slope staged(Event event,Snow wanted){
        List<Snow> list=snows();
        Snow next=wanted==null?snow:list.contains(wanted)?wanted:list.get(0);
        return event==this.event && next==snow?this:of(track,named,difficulty,profiled,event,wild,next,true);
    }
    /** Neiges proposées. Les bosses demandent une rouge, une noire, ou une trace GPS aussi raide. */
    List<Snow> snows(){
        List<Snow> list=new ArrayList<>();
        if(!wild)list.add(Snow.GROOMED);
        list.add(Snow.POWDER);
        if(difficulty.equals("intermediate") || difficulty.equals("advanced") || difficulty.equals("other") && drop()/Math.max(1,length)>=.25)list.add(Snow.MOGULS);
        return list;
    }

    private static boolean smooth(double[] t){return t[0]>=.1 && t[0]<=.48 && Math.abs(t[1])<.4;}
    private double fall(double a,double b){return (interpolate(a)[2]-interpolate(b)[2])/(b-a);}
    private double rupture(double d){
        double[] a=interpolate(Math.max(0,d-25)), m=interpolate(d), b=interpolate(Math.min(length,d+25));
        return Math.abs((a[2]-m[2])/Math.max(1,m[3]-a[3])-(m[2]-b[2])/Math.max(1,b[3]-m[3]));
    }
    private double[] terrain(double d){
        double[] a=interpolate(Math.max(0,d-22)), m=interpolate(d), b=interpolate(Math.min(length,d+22));
        double cross=(m[1]-a[1])*(b[0]-m[0])-(m[0]-a[0])*(b[1]-m[1]);
        double bend=Math.tanh(3*cross/Math.max(1,(m[3]-a[3])*(b[3]-m[3])));
        return new double[]{Math.min(.6,Math.max(0,(a[2]-b[2])/Math.max(1,b[3]-a[3]))),bend};
    }
    int index(double d){
        int low=0,high=distance.length-1;
        while(low<high){int mid=(low+high+1)/2;if(distance[mid]<=d)low=mid;else high=mid-1;}
        return low;
    }
    private double[] interpolate(double d){
        int i=index(d);
        if(i+1>=distance.length)return new double[]{east[i],north[i],altitude[i],distance[i]};
        double t=(d-distance[i])/(distance[i+1]-distance[i]);
        return new double[]{east[i]+(east[i+1]-east[i])*t,north[i]+(north[i+1]-north[i])*t,altitude[i]+(altitude[i+1]-altitude[i])*t,d};
    }
    /** Est, nord, altitude, distance. */
    double[] point(double d){return interpolate(Math.min(length,Math.max(0,d)));}
    double drop(){return Math.max(0,altitude[0]-altitude[altitude.length-1]);}
    double top(){return Math.min(event.top,shortest/1.10);}
    /** Tremplins et bosses naturelles. */
    int jumps(){int n=bumps.length;for(Gate g:gates)if(g.ramp())n++;return n;}
    double interval(int i){return gates[i].distance-(i==0?0:gates[i-1].distance);}

    List<Event> events(){
        double grade=drop()/Math.max(1,length);
        boolean hard=difficulty.equals("intermediate") || difficulty.equals("advanced") || difficulty.equals("other");
        List<Event> list=new ArrayList<>();
        list.add(Event.FREE);
        if(wild || snow!=Snow.GROOMED)return list;
        if(length>=120 && grade>=.18 && !difficulty.equals("novice"))list.add(Event.SLALOM);
        if(length>=150 && grade>=.10)list.add(Event.GIANT);
        if(hard && length>=900 && drop()>=230 && grade>=.19)list.add(Event.SUPERG);
        if(hard && length>=1500 && drop()>=400 && grade>=.21)list.add(Event.DOWNHILL);
        return list;
    }
    Event best(Event wanted){
        List<Event> list=events();
        return list.contains(wanted)?wanted:list.contains(Event.GIANT)?Event.GIANT:Event.FREE;
    }
    /** Courbure du tracé vu de dessus, en radians par mètre, positive à droite. Directions prises sur 24 m. */
    double bend(double d){
        double[] a=point(d-24), b=point(d), c=point(d+24);
        double ux=b[0]-a[0], uy=b[1]-a[1], vx=c[0]-b[0], vy=c[1]-b[1];
        if(!(hypot(ux,uy)>1 && hypot(vx,vy)>1))return 0;
        return Math.max(-.05,Math.min(.05,Math.atan2(uy*vx-ux*vy,ux*vx+uy*vy)/24));
    }
    double ramp(double d,double lane){
        for(Gate g:gates)if(g.ramp() && d>=g.jump && d<=g.jump+RAMP && Math.abs(lane-g.offset)<=RAMP_HALF)return rampHeight(d-g.jump);
        return 0;
    }
    /** Zone d'appel, juste avant la cassure d'une bosse. */
    boolean calling(double d){for(Bump b:bumps)if(d>b.distance-CALL && d<=b.distance)return true;return false;}
    /** Ligne idéale entre deux portes, partagée par la trace bleue et le pilote. */
    double line(double d,int next,double lead){
        Gate gate=gates[next];
        double from=next==0?0:gates[next-1].offset, start=next==0?0:gates[next-1].distance;
        double phase=Math.min(1,Math.max(0,(d-start)/((gate.ramp()?gate.jump-4:gate.distance)-start)));
        return from+(gate.offset-from)*(.5-.5*Math.cos(Math.PI*Math.min(1,phase*lead)));
    }
}
