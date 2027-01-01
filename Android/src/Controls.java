package fr.jgrosjean.skiomigo;

import java.util.*;

/** Doigts posés sur l'écran à la consigne des skis. Portage de SkiControls, en points (dp). */
final class Controls {
    enum Mode {ARROWS,SLIDE,STICK,TILT,LANES}
    private enum Role {LEFT,RIGHT,STEER,PEDAL_BRAKE,PEDAL_TUCK,BRAKE,LANE}
    private static final class Finger {
        int id;
        Role role;
        double ax,ay,x,y,held;
        boolean lifted,swiped;
    }
    static final double REACH=62, PULL=84, BRAKE_START=32, PASSING=.13, CARVING=.32, LEAVE=.09, PEDALS=172;
    private Mode mode=Mode.ARROWS;
    double gain=1,width=375;
    double steer;
    boolean braking,used;
    private final List<Finger> fingers=new ArrayList<>();
    private double resting,overlap,leaving,turning;
    /** -1 gauche, 1 droite, 0 aucun. Côté en cours, puis côté du virage dérapé. */
    private int turned,drift;
    int line;

    void mode(Mode next){if(next!=mode){mode=next;reset();}}
    Mode mode(){return mode;}

    private Finger find(int id){for(Finger f:fingers)if(f.id==id && !f.lifted)return f;return null;}
    void began(int id,double x,double y){
        fingers.removeIf(f->f.id==id);
        Finger f=new Finger();
        f.id=id;f.role=role(x);f.ax=f.x=x;f.ay=f.y=y;
        fingers.add(f);
        used=true;
    }
    /** Un contact inconnu est adopté : aucun doigt posé ne reste sans effet. */
    void moved(int id,double x,double y){
        Finger f=find(id);
        if(f==null){began(id,x,y);return;}
        f.x=x;f.y=y;
        switch(f.role){
            // Un seul pouce peut passer d'un côté à l'autre sans se lever.
            case LEFT: if(width/2-x<-18)f.role=Role.RIGHT;break;
            case RIGHT: if(x-width/2<-18)f.role=Role.LEFT;break;
            case STEER:
                double reach=REACH/gain;
                f.ax=Math.min(x+reach,Math.max(x-reach,f.ax));
                // Dès que le pouce remonte, le frein se relâche.
                f.ay=Math.min(y+PULL,Math.max(y-PULL,f.ay));
                break;
            case PEDAL_BRAKE: case PEDAL_TUCK: f.role=pedal(x);break;
            case LANE:
                double dx=x-f.ax,dy=y-f.ay;
                if(dy>30 && dy>Math.abs(dx)){f.role=Role.BRAKE;f.swiped=true;}
                else if(Math.abs(dx)>Math.abs(dy)){
                    // Un balayage rapide arrive en un seul mouvement : compter tous ses crans.
                    int way=dx>0?1:-1;
                    while((x-f.ax)*way>=(f.swiped?44:16)){
                        f.ax+=way*(f.swiped?44:16);
                        f.ay=y;
                        f.swiped=true;
                        shift(way);
                    }
                }
                break;
            default:
        }
    }
    void ended(int id){
        Finger f=find(id);
        if(f==null)return;
        if(f.role==Role.LANE && !f.swiped)shift(f.x<width/2?-1:1);
        // Un appui plus court qu'une image compte quand même pour une image.
        if(f.held==0)f.lifted=true;else fingers.remove(f);
        promote();
    }
    void cancelled(int id){fingers.removeIf(f->f.id==id);promote();}
    void reset(){fingers.clear();rest();}
    /** Départ ou reprise. Un doigt déjà posé reste actif, mais part du neutre. */
    void rest(){
        steer=0;braking=false;resting=overlap=leaving=turning=0;turned=drift=0;
        for(Finger f:fingers){f.ax=f.x;f.ay=f.y;f.held=0;}
    }
    void restart(){line=0;used=false;rest();}
    private boolean any(Role role,boolean lifted){for(Finger f:fingers)if(f.role==role && (lifted || !f.lifted))return true;return false;}
    private Role role(double x){
        switch(mode){
            case ARROWS: return x<width/2?Role.LEFT:Role.RIGHT;
            case SLIDE: for(Finger f:fingers)if(!f.lifted)return Role.BRAKE;return Role.STEER;
            case STICK: return x>width-Math.min(PEDALS,width*.48)?pedal(x):Role.STEER;
            case TILT: return Role.BRAKE;
            default: return Role.LANE;
        }
    }
    private Role pedal(double x){return x>width-Math.min(PEDALS,width*.48)/2?Role.PEDAL_TUCK:Role.PEDAL_BRAKE;}
    /** Si le pouce qui dirige se lève, celui qui reste prend le relais depuis sa position. */
    private void promote(){
        if(mode!=Mode.SLIDE || any(Role.STEER,false))return;
        for(Finger f:fingers)if(!f.lifted){f.role=Role.STEER;f.ax=f.x;f.ay=f.y;return;}
    }
    private void shift(int way){line=Math.min(1,Math.max(-1,line+way));}
    static double curve(double input,double dead,double power){
        return Math.copySign(Math.pow(Math.min(1,Math.max(0,(Math.abs(input)-dead)/(1-dead))),power),input);
    }
    /** Touches tenues : 1 gauche, 2 droite, 4 frein, 8 schuss. */
    int held(){return (any(Role.LEFT,false)?1:0)|(any(Role.RIGHT,false)?2:0)|(any(Role.PEDAL_BRAKE,false)?4:0)|(any(Role.PEDAL_TUCK,false)?8:0);}
    /** Origine et position du pouce qui dirige. Vide s'il est levé. */
    double[] thumb(){for(Finger f:fingers)if(f.role==Role.STEER && !f.lifted)return new double[]{f.ax,f.ay,f.x,f.y};return new double[0];}

    /** Une fois par image, avant le moteur. `roll` : inclinaison, 0 sans capteur. */
    void update(double dt,double roll,Descent round){
        dt=Math.min(.1,Math.max(0,dt));
        double brake=0,tuck=-1;
        switch(mode){
            case ARROWS: brake=arrows(dt,round.command(round.heading),round.event==Slope.Event.SLALOM?1.5:1);break;
            case SLIDE: case STICK:
                steer=0;
                double[] t=thumb();
                if(t.length>0){
                    steer=curve((t[2]-t[0])/(REACH/gain),.04,1.25);
                    if(mode==Mode.SLIDE)brake=Math.min(1,Math.max(0,(t[3]-t[1]-BRAKE_START)/(PULL-BRAKE_START)));
                }
                if(mode==Mode.SLIDE){if(any(Role.BRAKE,true))brake=1;}
                else{
                    brake=any(Role.PEDAL_BRAKE,true)?1:0;
                    if(brake==0 && any(Role.PEDAL_TUCK,true))tuck=1;
                }
                break;
            case TILT:
                steer=curve(roll*gain,.07,1.2);
                brake=fingers.isEmpty()?0:1;
                break;
            case LANES:
                steer=round.toward(line*step(round.event));
                if(any(Role.BRAKE,true))brake=1;
        }
        braking=brake>0;
        // Le skieur se groupe dès qu'il ne freine plus. Seul un virage serré le redresse, jusqu'à moitié.
        resting=braking?0:resting+dt;
        round.steer=steer;
        round.brake=brake;
        round.tuck=tuck>=0?tuck:(mode==Mode.STICK?.7:1)*Math.min(1,Math.max(0,(resting-.2)/.35))*(1-.5*Math.min(1,Math.max(0,(Math.abs(steer)-.55)/.45)));
        for(Finger f:fingers)f.held+=Math.max(dt,1e-6);
        fingers.removeIf(f->f.lifted);
    }
    static double step(Slope.Event e){return e.amplitude*1.06;}

    /** Entrée visible dès la première image, plein angle après un appui long. */
    private double arrows(double dt,double angle,double quick){
        Finger left=null,right=null;
        for(Finger f:fingers){if(f.role==Role.LEFT)left=f;else if(f.role==Role.RIGHT)right=f;}
        int side;
        if(left!=null && right!=null){
            overlap+=dt;
            // Les deux pouces posés ensemble freinent tout de suite. Sinon le plus récent dirige.
            if(Math.abs(left.held-right.held)<.055 || overlap>PASSING)leaving=LEAVE;
            side=left.held<right.held?-1:1;
            int first=left.held>right.held?-1:1;
            if(overlap>PASSING && Math.abs(left.held-right.held)>CARVING)drift=first;
            if(drift!=0 && leaving>0){
                // Le premier pouce garde le virage, le second fait déraper.
                steer=drift*Math.min(1,Math.max(Math.abs(steer),.3)+dt*.7);
                turning=0;turned=0;
                return 1;
            }
            if(leaving>0){
                // Freiner garde la traversée en cours, puis la referme peu à peu.
                if(!braking)steer=angle;
                steer*=Math.exp(-dt/.8);
                turning=0;turned=0;
                return 1;
            }
        }else{
            overlap=0;
            int skidded=drift;
            drift=0;
            side=left!=null?-1:right!=null?1:0;
            // Après un dérapage, le pouce resté posé reprend le virage carvé.
            if(skidded!=0 && side==skidded){leaving=0;turned=skidded;turning=.3;}
            if(leaving>0 && side!=0){leaving-=dt;return 0;}
            leaving=0;
        }
        if(side==0){steer=0;turning=0;turned=0;return 0;}
        if(turned!=side){turned=side;turning=0;}
        double entry=Math.min(.5,.3*gain*quick),ramp=.6/gain/quick,t=Math.min(1,turning/ramp);
        steer=side*(entry+(1-entry)*t*t*(3-2*t));
        turning+=dt;
        return 0;
    }

    /** Roulis par rapport à la tenue au départ, debout comme presque à plat. */
    static final class Tilt {
        static final double FULL=17;
        private double neutral=Double.NaN,smooth=Double.NaN;
        private final ArrayDeque<Double> samples=new ArrayDeque<>();
        static double roll(double x,double y,double z){return Math.atan2(x,Math.hypot(y,z))*180/Math.PI;}
        /** Filtre à fréquence variable : calme à l'arrêt, presque sans retard pendant un geste. */
        void read(double angle,double dt){
            if(Double.isNaN(smooth) || dt<=0){smooth=angle;return;}
            double cutoff=2.2+.12*Math.abs(angle-smooth)/dt;
            smooth+=(angle-smooth)*(1-Math.exp(-2*Math.PI*cutoff*dt));
        }
        void settle(){if(!Double.isNaN(smooth)){samples.add(smooth);if(samples.size()>45)samples.removeFirst();}}
        void calibrate(){
            double sum=0;
            for(double v:samples)sum+=v;
            neutral=samples.isEmpty()?smooth:sum/samples.size();
            samples.clear();
        }
        double value(){return Double.isNaN(neutral) || Double.isNaN(smooth)?0:Math.max(-1.4,Math.min(1.4,(smooth-neutral)/FULL));}
    }

    /** Prise en main pendant une vraie descente. Portage de SkiLesson. */
    static final class Lesson {
        static final int CARVE=0,SCHUSS=1,SKID=2,BRAKE=3,TRICK=4;
        private final int[] steps;
        private int index,jumps;
        double progress;
        private double left,right,rest;
        Lesson(Mode mode){steps=mode==Mode.LANES?new int[]{CARVE,BRAKE,TRICK}:new int[]{CARVE,SCHUSS,SKID,BRAKE,TRICK};}
        int step(){return index<steps.length?steps[index]:-1;}
        int index(){return index;}
        int count(){return steps.length;}
        /** Une fois par image, après le moteur. */
        void watch(Descent r,double dt){
            rest=Math.max(0,rest-dt);
            int step=step();
            if(step<0 || rest!=0){jumps=r.jumps;return;}
            boolean grounded=!r.airborne && !r.falling;
            switch(step){
                case CARVE:
                    if(grounded && r.skid<.3 && Math.abs(r.steer)>.35){if(r.steer<0)left+=dt;else right+=dt;}
                    progress=(Math.min(1,left/.45)+Math.min(1,right/.45))/2;
                    break;
                case SCHUSS: if(grounded && r.tuck>.9 && Math.abs(r.heading)>.05)progress+=dt/.8;break;
                case SKID: if(grounded && r.skid>.5)progress+=dt/.35;break;
                case BRAKE: if(grounded && r.brake>.5 && r.skid<.35)progress+=dt/.5;break;
                default:
                    if(r.jumps>jumps && r.landSpins+r.landFlips>0)progress=1;
                    jumps=r.jumps;
            }
            if(progress>=1){index++;progress=0;rest=.9;}
        }
    }
}
