package fr.jgrosjean.skiomigo;

import java.util.*;

/** Mouvement du skieur. Portage de SkiRound, pas de 1/120 s, mêmes constantes. */
final class Descent {
    static final double PENALTY=3, GRAVITY=9.81, FRICTION=.040, DEEP=.085, UPRIGHT=.0044, TUCKED=.0024, NOTICEABLE=.35, TRACE=.2;
    static final double WIDEST=.60, HOLD=27, TRAINING=13, SKATING=1.8, SPIN=.55, FLIP=.70, SLACK=Math.PI/3;
    /** Le skieur laisse ses skis chercher la pente, bien plus vite qu'un objet qui glisse (1). Sans retard, c'est un rail. */
    static final double FALL_LINE=11;
    /** Part des bosses que les jambes n'absorbent pas, et élan que chacune leur prend. */
    static final double STIFF=.27, JOLT=.43;
    /** Vitesse verticale encaissée à la réception. Dans les bosses, on retombe souvent sur la face montante. */
    static final double TOUGHEST=10.5, BUMPIEST=6.5;
    enum Style {
        ALPINE(1,1,1,1.5,7), TELEMARK(.95,.86,1.03,1.2,7.5), MONOSKI(1.05,.82,.98,1.3,6.3), SNOWBOARD(1.08,.88,1.05,2.1,6.2);
        final double grip,response,drag,pop,push;
        Style(double grip,double response,double drag,double pop,double push){this.grip=grip;this.response=response;this.drag=drag;this.pop=pop;this.push=push;}
    }
    Style style=Style.ALPINE;
    Slope.Event event=Slope.Event.GIANT;
    /** Entraînement : allure limitée, piquets sans chute. Arcade : lignes exécutées pour le joueur. Hors Top 10. */
    boolean training,arcade,released;
    /** Consigne de -1 à 1 : l'angle des skis, jamais une position. */
    double steer;
    double heading,skid;
    /** Direction que gardent les skis sans appui. Elle suit la pente avec un petit retard quand la piste tourne. */
    double bearing;
    /** Accélération due à la courbe du tracé, en largeurs de piste par seconde². */
    private double swing;
    double distance,lane,lateral,glide=5.5,brake,tuck,elapsed,grade,load=1,top;
    int passed,score,jumps,flair,falls;
    /** 0 inconnu, 1 réussie, -1 manquée. */
    int hit;
    boolean playing,airborne;
    double height,rise,drift,airTime,impact;
    private double ramp=Double.NaN,charge,takeoff;
    private boolean boosted,called;
    boolean falling,straddled;
    double fallSide,fallTime,fallLong=2.6;
    /** Instant du dernier piquet touché quand l'allure est bridée. */
    double bumped=-9;
    /** Figures en l'air, en radians. */
    double spin,flip;
    private double spinGoal,flipGoal;
    private boolean spinReady,flipReady;
    /** Dernier saut : instant, durée, longueur, points, figures. */
    double landTime=-1,landAir,landLength;
    boolean landClean,landBoosted;
    int landPoints,landSpins,landFlips;
    final List<Double> splits=new ArrayList<>();
    final List<Float> trace=new ArrayList<>();

    /** Angle atteint commande à fond, resserré avec la vitesse. */
    static double widest(double glide){return WIDEST-.28*Math.min(1,Math.max(0,(glide-9)/17));}
    /** Ce que la posture retire au mouvement mesuré depuis l'axe : filer droit ne fait pas se pencher. */
    double sway(){return .68*swing-.33*glide*Math.sin(bearing)/9;}
    /** Consigne qui tient un angle de skis. L'inverse de celle du moteur. */
    double command(double angle){
        double most=widest(glide), room=angle>bearing?most-bearing:most+bearing;
        return clamp(-1,1,(angle-bearing)/Math.max(.05,room));
    }
    /** Angle demandé. Un appui franc donne toujours l'angle complet, même contre la courbe. */
    private double aimed(double most){
        double hand=clamp(-1,1,steer);
        return clamp(-most,most,bearing+hand*(most-bearing*(hand<0?-1:1)));
    }
    boolean capped(){return training && !released;}
    /** Bosse sous les skis : hauteur, pente et courbure dans le sens de la marche, position de 0 (creux) à 1 (crête). */
    double swell,slope,curve,crest;
    double lift(){return airborne?height:(Double.isNaN(ramp)?0:Slope.rampHeight(Math.max(0,distance-ramp)))+swell;}
    /** Élévation que suit la caméra. Le buste reste calme, les jambes avalent les bosses. */
    double hover(){return lift()-.8*(airborne?0:swell);}
    private final double[] here=new double[2];
    private void bump(Slope c){
        if(c.moguls==null){swell=slope=curve=crest=0;return;}
        // Un ski porte sur environ 1,6 m de neige.
        double reach=.8,dx=reach*Math.cos(heading),dy=reach*Math.sin(heading)/9;
        swell=c.moguls.height(distance,lane,here);crest=here[1];
        double back=c.moguls.height(distance-dx,lane-dy,null),ahead=c.moguls.height(distance+dx,lane+dy,null);
        slope=(ahead-back)/(2*reach);curve=(ahead+back-2*swell)/(reach*reach);
    }
    double attitude(){
        if(airborne)return Math.max(-.35,Math.min(.45,(Math.atan2(rise,Math.max(1,drift))+Math.atan(grade))*.55));
        return Double.isNaN(ramp)?Math.atan(slope):Math.atan(Slope.rampSlope(Math.max(0,distance-ramp)));
    }
    int missed(){return passed-score;}
    int points(){return Math.max(0,flair-missed()*50);}
    double total(){return elapsed+missed()*PENALTY;}
    double limit(Slope c){return capped()?Math.min(TRAINING,c.top()):c.top();}
    double speed(Slope c){return Math.min(glide,limit(c));}
    boolean finished(Slope c){return distance>=c.length && passed==c.gates.length && elapsed>0;}

    void advance(double dt,Slope c){
        if(!playing || !(dt>0))return;
        double remaining=Math.min(dt,.25);
        while(remaining>1e-9 && playing){
            double step=Math.min(remaining,1./120);
            integrate(step,c);
            remaining-=step;
        }
    }
    private static double clamp(double low,double high,double v){return Math.max(low,Math.min(high,v));}

    private void integrate(double step,Slope c){
        double d0=distance,l0=lane,t0=elapsed;
        double[] h0=c.point(distance-10), h1=c.point(distance), h2=c.point(distance+10);
        double above=(h0[2]-h1[2])/Math.max(1,h1[3]-h0[3]), below=(h1[2]-h2[2])/Math.max(1,h2[3]-h1[3]);
        grade=(h0[2]-h2[2])/Math.max(1,h2[3]-h0[3]);
        double cosine=1/Slope.hypot(1,grade), sine=grade*cosine, hollow=(above-below)/10*cosine*cosine*cosine;
        bump(c);
        charge+=(tuck-charge)*(1-Math.exp(-(tuck>charge?9:2.6)*step));
        impact=Math.max(0,impact-step*3);
        if(falling){
            fallTime+=step;
            glide=Math.max(1.2,glide-step*7.5);
            lateral*=Math.exp(-4*step);
            lane=clamp(-.93,.93,lane+lateral*step);
            double slide=glide*cosine;
            elapsed+=Math.min(step,(c.length-distance)/slide);
            distance=Math.min(c.length,distance+step*slide);
            heading=0;bearing=0;swing=0;
            if(fallTime>=fallLong){falling=false;glide=3;}
            record(d0,l0,t0,c);
            return;
        }
        if(airborne){
            load+=(0-load)*(1-Math.exp(-12*step));
            fly(step,cosine,sine,c);
            record(d0,l0,t0,c);
            return;
        }
        double pressure=clamp(0,1.8,cosine+glide*glide*(hollow+STIFF*curve*cosine*cosine)/GRAVITY);
        load+=(pressure-load)*(1-Math.exp(-9*step));
        // Sur un tremplin ou une bosse, le geste de frein est l'appel du saut. Il ne ralentit pas.
        boolean calling=!Double.isNaN(ramp) || c.calling(distance);
        if(calling){if(this.brake>.5 && charge>.45)called=true;}else called=false;
        double brake=calling?0:this.brake;
        // Quand la piste tourne, les skis gardent leur direction, puis la pente les ramène.
        double bend=c.bend(distance), turned=bend*glide*Math.cos(heading)*cosine*step;
        swing=bend*glide*glide/9;
        bearing=clamp(-WIDEST,WIDEST,(bearing-turned)*Math.exp(-step*FALL_LINE*GRAVITY*Math.max(0,sine)/Math.max(3,glide)));
        heading=clamp(-1.2,1.2,heading-turned);
        double before=heading;
        double grip=HOLD*style.grip*clamp(.6,1.2,load)*(1-.1*tuck);
        // Freiner en tournant met les skis en travers. Renverser d'un coup fait décrocher les carres.
        double whip=Math.min(.6,Math.max(0,Math.abs(aimed(widest(glide))-heading)-.45)*2);
        double pivot=Math.min(1,brake)*clamp(0,1,(Math.abs(steer)-.15)/.35);
        skid+=(Math.max(whip,pivot)-skid)*(1-Math.exp(-9*step));
        double aim=aimed(widest(glide)+.24*pivot*skid);
        // Relâcher ramène les skis en douceur. Les demander de l'autre côté les ramène plus vite, peu à peu :
        // au repos, le signe d'un arrondi ne doit rien décider.
        double across=aim*heading<0?Math.abs(aim):0;
        double delay=across>0 || Math.abs(aim)<Math.abs(heading)?.22-.1*Math.min(1,across/.15):.12;
        // Sur une crête, les spatules et les talons sont en l'air : c'est là qu'on tourne.
        double agility=style.response*(c.powder?.78:1)*(1+.45*crest)*(1+.5*skid);
        double quickest=Math.min(3.1*agility,grip*(1+.6*skid)/Math.max(4,glide));
        heading+=step*clamp(-quickest,quickest,(aim-heading)*agility/delay);
        // Le bord de la piste repousse vers l'intérieur, sans rebond.
        double room=Math.max(0,.93-Math.abs(lane))/.16;
        // La neige non damée du bord freine celui qui s'y laisse porter, pas celui qui la longe tout droit.
        double outward=Math.max(Math.abs(heading),aim*lane>0?Math.abs(aim):0);
        double soft=heading*lane>0?Math.max(0,1-room)*Math.min(1,outward/.01):0;
        if(room<1 && heading*lane>0)heading=Math.copySign(Math.min(Math.abs(heading),(WIDEST+.24*skid)*room),heading);
        lateral=glide*Math.sin(heading)/9;
        lane=clamp(-.93,.93,lane+lateral*step);

        double speed=speed(c), along=Math.cos(heading), push=.5+.5*along;
        double carving=.008*Math.abs(heading-before)/step*glide, air=(UPRIGHT+(TUCKED-UPRIGHT)*tuck)*style.drag;
        double drag=(c.powder?DEEP:FRICTION)*GRAVITY*load+air*glide*glide+carving+soft*3+(brake*(8.5-2.5*pivot)+2.5*skid*(1-brake))*clamp(.5,1.2,load)
            // Chaque bosse prise de face rend un peu d'élan aux jambes. Le creux en coûte moins.
            +JOLT*Math.max(0,-curve)*glide*glide;
        double climb=(Double.isNaN(ramp)?0:Slope.rampSlope(Math.max(0,distance-ramp)))+slope;
        // À basse vitesse le skieur pousse. Sur un plat, l'élan s'use pour de vrai.
        double stride=(1-Math.min(1,this.brake))*SKATING*Math.max(0,1-glide/style.push);
        glide=Math.min(limit(c),Math.max(1.5,glide+step*(GRAVITY*(sine-climb*cosine)*push-drag+stride)));
        top=Math.max(top,glide);

        double advance=speed*along*cosine;
        elapsed+=Math.min(step,(c.length-distance)/advance);
        distance=Math.min(c.length,distance+step*advance);
        Slope.Gate next=passed<c.gates.length?c.gates[passed]:null;
        if(Double.isNaN(ramp) && next!=null && next.ramp() && d0<next.jump && distance>=next.jump && Math.abs(lane-next.offset)<=Slope.RAMP_HALF)ramp=next.jump;
        Slope.Bump crossed=null;
        boolean near=false;
        for(Slope.Bump b:c.bumps){
            if(crossed==null && d0<b.distance && distance>=b.distance)crossed=b;
            if(Math.abs(b.distance-distance)<20)near=true;
        }
        if(!Double.isNaN(ramp)){
            double on=distance-ramp;
            boolean wide=Math.abs(lane-(next==null?lane:next.offset))>Slope.RAMP_HALF;
            if(on>=Slope.RAMP || wide){
                double s=Math.min(on,Slope.RAMP);
                ramp=Double.NaN;
                leave(advance,wide?0:Slope.rampSlope(s),Slope.rampHeight(s));
            }
        }else if(crossed!=null){
            // Décoller dans l'axe de la pente d'avant. Prise de travers, la bosse s'avale avec les jambes.
            if(Math.abs(lateral)<.5)leave(advance,grade-(crossed.after-Math.min(crossed.after-crossed.before,Slope.STRONGEST/advance)),.01);
        }else if(c.moguls!=null && cosine+glide*glide*(hollow+STIFF*curve*cosine*cosine)/GRAVITY<0){
            // Trop vite pour les jambes : la bosse renvoie en l'air.
            bump(c);
            leave(advance,slope,swell+.01);
        }else if(Math.abs(lateral)<.5 && cosine+glide*glide*hollow/GRAVITY<0 && !near)leave(advance,0,.01);
        record(d0,l0,t0,c);
    }
    private void tumble(boolean straddled){
        skid=0;
        falling=true;this.straddled=straddled;fallSide=lateral<0?-1:1;fallTime=0;fallLong=clamp(2.6,4.2,(glide-2)/7.5);
        falls++;ramp=Double.NaN;charge=0;
    }
    /** Consigne qui amène sur une ligne et s'y pose. */
    double toward(double line){
        double error=(line-lane)*9;
        return command(Math.asin(clamp(-.56,.56,error*2.7/Math.max(6,glide))));
    }
    private void leave(double speed,double climb,double height){
        airborne=true;airTime=0;skid=0;
        spin=flip=spinGoal=flipGoal=0;
        // La commande tenue au décollage reste celle du virage.
        spinReady=Math.abs(steer)<.12;flipReady=brake<.1;
        this.height=height;drift=speed;
        boosted=called || charge>Math.max(.45,tuck+.15) && tuck<.72;
        called=false;
        rise=speed*(climb-grade)+(boosted?style.pop:0);
        charge=0;takeoff=distance;
    }
    private void fly(double step,double cosine,double sine,Slope c){
        double air=UPRIGHT+(TUCKED-UPRIGHT)*tuck;
        drift=Math.max(3,drift-step*air*drift*drift);
        height+=(rise+grade*drift)*step-.5*GRAVITY*step*step;
        rise-=GRAVITY*step;
        // En l'air aussi, on va tout droit quand la piste tourne.
        double bend=c.bend(distance);
        swing=bend*drift*drift/9;
        lateral-=swing*step;
        bearing=clamp(-WIDEST,WIDEST,bearing-bend*drift*step);
        lane=clamp(-.93,.93,lane+lateral*step);
        airTime+=step;
        trick(step);
        glide=Math.min(limit(c),Math.sqrt(drift*drift+rise*rise+81*lateral*lateral));
        elapsed+=Math.min(step,(c.length-distance)/drift);
        distance=Math.min(c.length,distance+step*drift);
        bump(c);
        if(height>swell && distance<c.length)return;
        double shock=Math.max(0,(slope*drift-rise-grade*drift)*cosine), parallel=drift*cosine-rise*sine;
        glide=Math.max(5,Math.min(limit(c),Slope.hypot(parallel,9*lateral)*(1-Math.min(.22,Math.max(0,shock-4)*.035))));
        airborne=false;
        heading=clamp(-WIDEST,WIDEST,Math.asin(clamp(-.9,.9,9*lateral/Math.max(5,glide))));
        height=0;rise=0;
        impact=Math.min(1,shock/7);
        load=Math.min(1.8,1+shock*.11);
        // Une rotation presque finie se rattrape, une moitié de tour non.
        double missing=Math.max(Math.abs(spinGoal-spin),flipGoal-flip);
        int turns=(int)Math.round(Math.abs(spinGoal)/(2*Math.PI)), loops=(int)Math.round(flipGoal/(2*Math.PI));
        spin=flip=spinGoal=flipGoal=0;
        if(missing>SLACK){tumble(false);return;}
        if(airTime<NOTICEABLE)return;
        if(Math.abs(lateral)>.8 || shock>(c.moguls==null?TOUGHEST:BUMPIEST)){tumble(false);return;}
        landClean=Math.abs(lateral)<.3 && Math.abs(steer)<.5;
        landPoints=(int)Math.round(airTime*100)+(boosted?25:0)+(landClean?40:0)+200*turns*(turns+1)/2+300*loops*(loops+1)/2;
        landSpins=turns;landFlips=loops;
        jumps++;flair+=landPoints;
        landTime=elapsed;landAir=airTime;landLength=distance-takeoff;landBoosted=boosted;
    }
    /** Un appui de côté lance un tour, le frein un salto. Trop tard pour finir, rien ne part. */
    private void trick(double step){
        double turn=2*Math.PI, sink=rise+grade*drift;
        double left=(sink+Math.sqrt(Math.max(0,sink*sink+2*GRAVITY*Math.max(0,height))))/GRAVITY;
        if(Math.abs(steer)<.12)spinReady=true;
        else if(spinReady && Math.abs(steer)>(arcade?.8:.28) && left>SPIN*.75 && (spinGoal==0 || steer*spinGoal>0)){
            spinGoal+=Math.copySign(turn,steer);
            spinReady=false;
        }
        if(brake<.1)flipReady=true;
        else if(flipReady && brake>.5 && left>FLIP*.72){flipGoal+=turn;flipReady=false;}
        spin+=clamp(-step*turn/SPIN,step*turn/SPIN,spinGoal-spin);
        flip+=Math.min(step*turn/FLIP,flipGoal-flip);
    }
    private void record(double d0,double l0,double t0,Slope c){
        top=Math.max(top,glide);
        if(trace.size()/3*TRACE<=elapsed){trace.add((float)distance);trace.add((float)lane);trace.add((float)lift());}
        if(passed<c.gates.length){
            Slope.Gate gate=c.gates[passed];
            if(distance>=gate.distance){
                double fraction=(gate.distance-d0)/Math.max(.000001,distance-d0), crossing=l0+(lane-l0)*fraction;
                hit=gate.open || Math.abs(crossing-gate.offset)<=gate.clearance()?1:-1;
                // Du piquet au bord du fanion, il y a contact. Plus loin, la porte est simplement manquée.
                if(hit<0 && !falling && lift()<1.6 && Math.abs(crossing-gate.offset)<gate.reach()){
                    if(capped()){bumped=elapsed;glide=Math.max(5,glide*.55);}else tumble(true);
                }
                if(hit>0)score++;
                passed++;
                splits.add(t0+(elapsed-t0)*fraction+missed()*PENALTY);
            }else if(gate.distance-distance<c.interval(passed)*.45)hit=0;
        }
        if(distance>=c.length){playing=false;hit=0;brake=0;tuck=0;falling=false;}
    }
    /** Ligne prise un peu à l'intérieur avant un saut dans un virage : en l'air, le skieur sera porté vers l'extérieur. */
    private double hold(double line,Slope c){
        double lip=Double.NaN;
        if(passed<c.gates.length && c.gates[passed].ramp())lip=c.gates[passed].jump+Slope.RAMP;
        else for(Slope.Bump b:c.bumps)if(b.distance>distance){lip=b.distance;break;}
        if(!(lip-distance>=0 && lip-distance<=35))return line;
        double shift=c.bend(lip+10)*glide*glide/18;
        return clamp(-.75,.75,line+clamp(-.25,.25,shift*.6));
    }
    /** Ligne la plus creuse quelques mètres devant, sans traverser toute la piste. */
    double rut(Slope c){
        double best=Double.POSITIVE_INFINITY,found=0;
        for(int k=-6;k<=6;k++){
            double line=clamp(-.6,.6,lane+k*.05),rise=c.moguls==null?0:c.moguls.height(distance+7,line,null);
            double cost=rise+.25*Math.abs(line-lane)+.05*line*line;
            if(cost<best){best=cost;found=line;}
        }
        return found;
    }
    /** Montrer un instant enregistré au GPS. Rien n'est simulé : ni pente, ni frein, ni saut.
     *  `turning` est l'accélération latérale, en largeurs par seconde². */
    void show(Slope c,double distance,double lane,double lateral,double turning,double speed,double time,boolean playing){
        this.distance=clamp(0,c.length,distance);
        this.lane=clamp(-.93,.93,lane);
        this.lateral=lateral;
        heading=Math.atan2(9*lateral,Math.max(6,speed));
        steer=clamp(-1,1,turning*.8);
        glide=speed;
        elapsed=time;
        // Un skieur rapide et droit se baisse un peu.
        tuck=.7*clamp(0,1,(speed-14)/8)*(1-Math.abs(steer));
        double[] a=c.point(distance-10),b=c.point(distance+10);
        grade=(a[2]-b[2])/Math.max(1,b[3]-a[3]);
        load=1/Slope.hypot(1,grade);
        this.playing=playing;
    }
    /** Conduite automatique, pour les temps de référence et les prises de vue. */
    void pilot(Slope c,double limit){
        brake=Math.min(1,Math.max(0,(glide-limit)*.6));
        tuck=0;
        if(airborne){steer=0;brake=0;return;}
        // Dans les bosses, suivre les creux.
        if(c.moguls!=null){steer=toward(rut(c));return;}
        if(passed>=c.gates.length){steer=toward(hold(0,c));brake=0;tuck=1;return;}
        steer=toward(hold(c.line(distance,passed,1.55),c));
        Slope.Gate g=c.gates[passed];
        if(g.ramp() && distance>g.jump-14 && distance<g.jump+Slope.RAMP-1.2)tuck=1;
        boolean lip=g.ramp() && Math.abs(distance-g.jump-Slope.RAMP)<1.3;
        for(Slope.Bump b:c.bumps){
            if(distance>b.distance-16 && distance<b.distance-1.5)tuck=1;
            if(distance>=b.distance-1.5 && distance<=b.distance)lip=true;
        }
        // Hors slalom, un bon skieur reste groupé et se relève sur la lèvre : c'est l'appel.
        if(c.event!=Slope.Event.SLALOM && c.event!=Slope.Event.FREE && brake==0)tuck=lip?0:Math.abs(steer)<.55?1:.5;
    }
    /** Une descente proposée dure plus de 45 s pour un bon joueur. */
    static boolean lasting(Slope plain){return reference(plain.staged(plain.best(Slope.Event.GIANT)),Style.ALPINE)[0]*1.2>45;}
    /** Temps et points de référence des médailles : meilleure des conduites automatiques. */
    static double[] reference(Slope c,Style style){
        double best=Double.POSITIVE_INFINITY;
        int points=0;
        for(double limit=8;limit<=40;limit+=2){
            if(Thread.interrupted())return new double[]{0,0};
            Descent r=new Descent();
            r.style=style;r.playing=true;
            while(r.playing){
                r.pilot(c,limit);
                // La dernière tentative vise chaque porte au plus court, en schuss.
                if(limit==40 && !r.airborne && c.moguls==null){
                    r.tuck=1;r.brake=0;
                    if(r.passed<c.gates.length)r.steer=r.toward(r.hold(c.gates[r.passed].offset,c));
                }
                r.advance(1./30,c);
            }
            if(r.finished(c))best=Math.min(best,r.total());
            points=Math.max(points,r.points());
        }
        return new double[]{Double.isInfinite(best)?0:best,points};
    }
}
