package fr.jgrosjean.skiomigo;

import static fr.jgrosjean.skiomigo.Scenery.*;
import java.util.*;

/** Remontées, gares et arrivée. Portage de SkiResort. Tout est illustratif, pas un inventaire technique. */
final class Resort {
    enum Kind {
        CHAIR(11,7,75,27,2.7f), GONDOLA(14,8,105,62,2.9f), MIXED(12,7.5f,90,34,2.8f), CABLE_CAR(26,12,420,0,4.2f),
        DRAG(6.5f,4.6f,48,21,1.1f), ROPE(1.1f,.7f,30,0,.5f), CARPET(0,0,0,0,0), RAIL(0,0,0,0,0);
        /** Hauteur du câble au pylône, garde au sol, écart des pylônes et des véhicules, demi-voie. */
        final float height,clearance,span,gap,gauge;
        Kind(float height,float clearance,float span,float gap,float gauge){this.height=height;this.clearance=clearance;this.span=span;this.gap=gap;this.gauge=gauge;}
        static Kind of(String raw){
            switch(raw){
                case "gondola": return GONDOLA;
                case "mixed_lift": return MIXED;
                case "cable_car": return CABLE_CAR;
                case "drag_lift": case "t-bar": case "platter": case "j-bar": return DRAG;
                case "rope_tow": return ROPE;
                case "magic_carpet": return CARPET;
                case "funicular": case "railway": return RAIL;
                default: return CHAIR;
            }
        }
    }
    enum Maker {LEITNER,DOPPELMAYR,POMA,BARTHOLET,GMM,MONTAZ,OTHER}
    /** Modèle dessiné, d'après la fiche de l'appareil. Sans fiche, un appareil neutre. */
    static final class Look {
        Maker maker=Maker.OTHER;
        int seats=4;
        boolean detachable,bubble;
        /** Distance entre deux véhicules, en mètres. */
        float gap=21;
        Look(){}
        /** Une valeur inconnue vaut null. `length` : longueur de la ligne, pour en déduire la vitesse. */
        Look(Kind kind,String report,String brand,Integer occupancy,Boolean clamp,Boolean bubble,Double speed,Integer duration,Double flow,double length){
            String slug=report==null?"":report, all=((brand==null?"":brand)+" "+slug).toLowerCase(Locale.ROOT);
            String[] names={"leitner","doppelmayr","garaventa","bartholet","montaz","g.m.m","gmm","poma"};
            Maker[] makers={Maker.LEITNER,Maker.DOPPELMAYR,Maker.DOPPELMAYR,Maker.BARTHOLET,Maker.MONTAZ,Maker.GMM,Maker.GMM,Maker.POMA};
            for(int i=names.length-1;i>=0;i--)if(all.contains(names[i]))maker=makers[i];
            // « tsd6-du-rouet-leitner-60 » : type, places et marque.
            java.util.regex.Matcher m=java.util.regex.Pattern.compile("\\d+").matcher(slug.substring(0,Math.min(5,slug.length())));
            seats=occupancy!=null?occupancy:m.find()?Integer.parseInt(m.group()):4;
            detachable=clamp!=null?clamp:slug.startsWith("tsd") || slug.startsWith("tcd");
            this.bubble=bubble!=null && bubble;
            if(kind!=Kind.CHAIR)return;
            seats=Math.min(8,Math.max(1,seats));
            if(speed==null && duration!=null && duration>60 && length>200)speed=length/duration;
            // Une pince fixe ne dépasse guère 3 m/s.
            if(clamp==null && !detachable)detachable=speed!=null?speed>3.2:seats>=6 || this.bubble && seats>=4;
            if(flow!=null && flow>300){
                double pace=speed!=null?Math.min(7,Math.max(1.5,speed)):detachable?5:2.4;
                gap=(float)Math.min(70,Math.max(10,pace*3600*seats/flow));
            }else gap=detachable?36:21;
        }
        float half(){return .16f+seats*.25f;}
        float gauge(){return seats>=6?3.05f:seats>=4?2.6f:2.1f;}
    }
    static final class Lift {
        final String name;
        final Kind kind;
        final Look look;
        final double[] path;
        Lift(String name,Kind kind,Look look,double[] path){this.name=name;this.kind=kind;this.look=look;this.path=path;}
    }
    /** Ce que la piste trouve à son arrivée. */
    enum Place {WILD,LIFT,FRONT}

    /** Repère local : avant, travers, hauteur. */
    private static final class Spot {
        final float[] p,d,c;
        Spot(float[] p,float[] d){this(p,d,cross(d,UP));}
        Spot(float[] p,float[] d,float[] c){this.p=p;this.d=d;this.c=c;}
        float[] at(double x,double y,double z){
            return new float[]{(float)(p[0]+d[0]*x+c[0]*y),(float)(p[1]+d[1]*x+c[1]*y+z),(float)(p[2]+d[2]*x+c[2]*y)};
        }
        Spot move(double x,double y,double z){return new Spot(at(x,y,z),d,c);}
    }
    /** Tracé, longueurs cumulées et position le long de la ligne. */
    private static final class Line {
        final List<float[]> points;
        final float[] marks;
        Line(List<float[]> points){
            this.points=points;
            marks=new float[points.size()];
            for(int i=1;i<marks.length;i++)marks[i]=marks[i-1]+length(sub(points.get(i),points.get(i-1)));
        }
        float length(){return marks[marks.length-1];}
        private static float length(float[] v){return (float)Math.sqrt(dot(v,v));}
        Spot at(float s){
            int i=1;
            while(i<marks.length-1 && marks[i]<s)i++;
            float[] a=points.get(i-1),b=points.get(i);
            float t=Math.max(0,Math.min(1,(s-marks[i-1])/Math.max(.01f,marks[i]-marks[i-1])));
            return new Spot(add3(a,mul(sub(b,a),t)),unit(sub(b,a)));
        }
    }
    private final Scenery s;
    Resort(Scenery scenery){s=scenery;}

    private Mesh mesh(String name){return s.mesh(name);}
    private void beam(String name,float[] a,float[] b,double r){mesh(name).beam(a,b,(float)r);}
    private void quad(String name,float[] a,float[] b,float[] c,float[] d){mesh(name).quad(a,b,c,d);}
    private static final String[] LIVERIES={"cabins","blue","white","orange"};
    /** Couleur stable d'une ligne. La vraie livrée n'est pas dans le plan. */
    private static String livery(String name){
        int n=7;
        for(int c:name.codePoints().toArray())n=(n*31+c)%9973;
        return LIVERIES[n%4];
    }
    private static float flat(float[] a,float[] b){return (float)Math.hypot(a[0]-b[0],a[2]-b[2]);}
    private static float[] level(float[] v){return new float[]{v[0],0,v[2]};}

    /** Dessine les remontées du plan, puis renvoie les gares de départ. */
    List<float[]> install(List<Lift> lifts,float[] low,float[] high){
        List<float[]> starts=new ArrayList<>();
        for(Lift lift:lifts){
            List<float[]> path=new ArrayList<>();
            for(int i=0;i+1<lift.path.length;i+=2){
                float[] p=s.local(lift.path[i],lift.path[i+1]);
                if(path.isEmpty() || Line.length(sub(path.get(path.size()-1),p))>1)path.add(p);
            }
            if(path.size()<2 || !crosses(path,low,high))continue;
            // La piste du jeu est plus large que la vraie : écarter les gares du damage.
            for(int i:new int[]{0,path.size()-1}){
                float[] p=path.get(i),near=s.axis(p[0],p[2]);
                if(near==null || near[0]>=19)continue;
                float[] center=level(s.full[(int)near[2]].center),away=sub(p,center);
                if(Line.length(away)<.5)away=cross(sub(path.get(i==0?1:path.size()-2),p),UP);
                if(Line.length(away)>.01)path.set(i,add3(center,mul(unit(away),19)));
            }
            Line line=new Line(path);
            float[] a=path.get(0),b=path.get(path.size()-1);
            float first=s.soil(a[0],a[2]),last=s.soil(b[0],b[2]);
            if(line.length()<=15 || Float.isNaN(first) || Float.isNaN(last))continue;
            starts.add(first<=last?up(a,first):up(b,last));
            String paint=livery(lift.name);
            List<Spot> ends=new ArrayList<>();
            if(lift.kind==Kind.DRAG || lift.kind==Kind.ROPE || lift.kind==Kind.CARPET){
                // Rien ne passe au ras de la neige en travers de la piste.
                List<Line> parts=beside(path);
                for(Line part:parts)if(lift.kind==Kind.CARPET)carpet(part);else cable(part,lift.kind,lift.look,paint);
                if(!parts.isEmpty()){ends.add(parts.get(0).at(0));Line end=parts.get(parts.size()-1);ends.add(back(end.at(end.length())));}
            }else{
                if(lift.kind!=Kind.RAIL)cable(line,lift.kind,lift.look,paint);
                ends.add(line.at(0));ends.add(back(line.at(line.length())));
            }
            for(Spot e:ends){
                float y=s.soil(e.p[0],e.p[2]);
                if(s.clear(e.p)>15 && !Float.isNaN(y))station(up(e.p,y),e.d,lift.kind,lift.look,paint);
            }
        }
        return starts;
    }
    private static Spot back(Spot e){return new Spot(e.p,mul(e.d,-1));}
    private static boolean crosses(List<float[]> path,float[] low,float[] high){
        for(int i=1;i<path.size();i++)for(int k=0;k<=16;k++){
            float[] a=path.get(i-1),p=add3(a,mul(sub(path.get(i),a),k/16f));
            if(p[0]>low[0] && p[0]<high[0] && p[2]>low[2] && p[2]<high[2])return true;
        }
        return false;
    }
    /** Téléski ou tapis : longer la piste à 18 m de l'axe, et couper la ligne là où elle traverse. */
    private List<Line> beside(List<float[]> path){
        Line whole=new Line(path);
        float room=18,side=0;
        int count=Math.max(2,(int)(whole.length()/8));
        List<List<float[]>> parts=new ArrayList<>();
        List<float[]> part=new ArrayList<>();
        for(int i=0;i<=count;i++){
            float[] p=level(whole.at(whole.length()*i/count).p),near=s.axis(p[0],p[2]);
            if(near!=null){
                Frame f=s.full[(int)near[2]];
                float[] right=unit(level(f.right)),center=level(f.center),away=sub(p,f.center);
                float now=away[0]*right[0]+away[2]*right[2]>=0?1:-1;
                if(near[0]<room){
                    if(side==0)side=now;
                    p=add3(center,mul(right,side*room));
                    // Dans un lacet, l'écart peut tomber sur l'autre branche.
                    if(s.clear(p)<room-3){if(part.size()>3)parts.add(part);part=new ArrayList<>();continue;}
                }else{
                    if(side!=0 && now!=side){if(part.size()>3)parts.add(part);part=new ArrayList<>();}
                    side=now;
                }
            }else side=0;
            if(!part.isEmpty() && Line.length(sub(part.get(part.size()-1),p))<2)continue;
            part.add(p);
        }
        if(part.size()>3)parts.add(part);
        List<Line> out=new ArrayList<>();
        for(List<float[]> points:parts){
            List<float[]> soft=new ArrayList<>(points);
            for(int i=1;i<points.size()-1;i++){
                float[] p=mul(add3(add3(points.get(i-1),mul(points.get(i),2)),points.get(i+1)),.25f);
                if(s.clear(p)>room-2)soft.set(i,p);
            }
            Line line=new Line(soft);
            if(line.length()>30)out.add(line);
        }
        return out;
    }

    private float soil(Line line,float at){float[] p=line.at(at).p;return s.soil(p[0],p[2]);}
    private void cable(Line line,Kind kind,Look look,String paint){
        float gauge=kind==Kind.CHAIR?look.gauge():kind.gauge,gap=kind==Kind.CHAIR?look.gap:kind.gap,length=line.length();
        // Pylônes hors de la piste : décaler, sinon allonger la portée.
        int count=Math.max(1,Math.round(length/kind.span));
        List<Float> found=new ArrayList<>(Collections.singletonList(0f));
        for(int i=1;i<count;i++){
            float middle=length*i/count;
            for(float shift=0;shift<=kind.span*.4f;shift+=4){
                if(s.clear(line.at(middle+shift).p)>14){found.add(middle+shift);break;}
                if(s.clear(line.at(middle-shift).p)>14){found.add(middle-shift);break;}
            }
        }
        found.add(length);
        Collections.sort(found);
        int n=found.size();
        float[] marks=new float[n],tops=new float[n];
        for(int i=0;i<n;i++){
            marks[i]=found.get(i);
            float y=soil(line,marks[i]);
            if(Float.isNaN(y))return;
            tops[i]=y+(i==0 || i==n-1?Math.min(kind.height,kind==Kind.CABLE_CAR?9:5):kind.height);
        }
        // Relever les appuis tant qu'une bosse ou la piste réduit la garde au sol.
        for(int pass=0;pass<3;pass++)for(int i=0;i<n-1;i++){
            float missing=0;
            for(int k=1;k<8;k++){
                float t=k/8f,at=marks[i]+(marks[i+1]-marks[i])*t,y=soil(line,at);
                if(Float.isNaN(y))continue;
                // Au-dessus de la piste, laisser passer aussi la caméra.
                float room=kind.clearance+(s.clear(line.at(at).p)<16?3.5f:0);
                float margin=Math.min(1,(i==0?t:1)*4)*Math.min(1,(i==n-2?1-t:1)*4);
                missing=Math.max(missing,y+room*margin-(tops[i]+(tops[i+1]-tops[i])*t-droop(marks,i,t,kind)));
            }
            if(missing<=0)continue;
            if(i>0)tops[i]+=missing;
            if(i+1<n-1)tops[i+1]+=missing;
            if(n==2){tops[0]+=missing;tops[1]+=missing;}
        }
        for(int i=1;i<n-1;i++){
            Spot e=line.at(marks[i]);
            float y=soil(line,marks[i]);
            pylon(e.move(0,0,tops[i]),(Float.isNaN(y)?tops[i]-kind.height:y)-2-tops[i],kind,gauge);
        }
        Mesh steel=mesh("steel");
        for(int i=0;i<n-1;i++){
            int pieces=Math.max(2,Math.min(12,(int)((marks[i+1]-marks[i])/18)));
            Spot last=null;
            for(int k=0;k<=pieces;k++){
                float at=marks[i]+(marks[i+1]-marks[i])*k/pieces;
                Spot now=rope(line,marks,tops,at,kind);
                if(last!=null)for(int side=-1;side<=1;side+=2){
                    if(kind==Kind.CABLE_CAR)for(int twin=-1;twin<=1;twin+=2)steel.beam(last.at(0,gauge*(side+twin*.08),0),now.at(0,gauge*(side+twin*.08),0),.06f);
                    else steel.beam(last.at(0,gauge*side,0),now.at(0,gauge*side,0),kind==Kind.ROPE?.03f:.05f);
                }
                last=now;
            }
        }
        if(kind==Kind.CABLE_CAR){
            bigCabin(rope(line,marks,tops,length*.38f,kind).move(0,gauge,0),paint);
            bigCabin(rope(line,marks,tops,length*.62f,kind).move(0,-gauge,0),paint);
            return;
        }
        if(gap<=0)return;
        for(int k=0;k<(int)((length-24)/gap);k++)for(int side=-1;side<=1;side+=2){
            float at=14+(k+(side>0?0:.5f))*gap;
            if(at>=length-12)continue;
            Spot p=rope(line,marks,tops,at,kind).move(0,gauge*side,0);
            if(kind==Kind.DRAG){
                float y=soil(line,at);
                perch(p,Float.isNaN(y)?p.p[1]-5:y,side>0 && k%3!=1 && s.clear(p.p)>14);
            }else if(kind==Kind.GONDOLA || kind==Kind.MIXED && k%3==0)cabin(p,paint);
            else chair(p,look,side>0?Math.min(look.seats,new int[]{2,0,4,1,3}[k%5]):0,s.clear(p.p)<95);
        }
    }
    private static float droop(float[] marks,int i,float t,Kind kind){return 4*t*(1-t)*(marks[i+1]-marks[i])*(kind==Kind.CABLE_CAR?.035f:.018f);}
    private static Spot rope(Line line,float[] marks,float[] tops,float at,Kind kind){
        int i=0;
        while(i<marks.length-2 && marks[i+1]<at)i++;
        float t=(at-marks[i])/Math.max(.01f,marks[i+1]-marks[i]);
        return line.at(at).move(0,0,tops[i]+(tops[i+1]-tops[i])*t-droop(marks,i,t,kind));
    }
    /** `e` au sommet, `foot` : hauteur du pied, négative. */
    private void pylon(Spot e,float foot,Kind kind,float gauge){
        s.pylons.add(e.at(0,0,foot));
        double arm=gauge+.5;
        if(kind==Kind.ROPE)beam("steel",e.at(0,0,foot),e.at(0,0,.1),.06);
        else if(kind==Kind.DRAG){
            beam("light",e.at(0,0,foot),e.at(0,0,.5),.13);
            beam("light",e.at(0,-arm,.3),e.at(0,arm,.3),.09);
            for(int side=-1;side<=1;side+=2)beam("steel",e.at(-.5,gauge*side,0),e.at(.5,gauge*side,0),.1);
        }else if(kind==Kind.CABLE_CAR){
            // Pylône en treillis.
            int[][] corners={{-1,-1},{1,-1},{1,1},{-1,1}};
            for(int i=0;i<4;i++){
                int[] m=corners[i],q=corners[(i+1)%4];
                float[] a=e.at(m[1]*3.4,m[0]*3.4,foot),b=e.at(m[1]*1.1,m[0]*1.1,0),u=e.at(q[1]*3.4,q[0]*3.4,foot),v=e.at(q[1]*1.1,q[0]*1.1,0);
                beam("light",a,b,.2);
                for(int k=0;k<5;k++)beam("light",add3(a,mul(sub(b,a),k/5f)),add3(u,mul(sub(v,u),(k+1)/5f)),.09);
            }
            beam("light",e.at(0,-arm,0),e.at(0,arm,0),.4);
        }else{
            beam("light",e.at(0,0,foot),e.at(0,0,.9),kind==Kind.GONDOLA?.48:.36);
            beam("light",e.at(0,-arm,.6),e.at(0,arm,.6),.2);
            // Trains de galets.
            for(int side=-1;side<=1;side+=2){
                beam("steel",e.at(-1.7,gauge*side,.16),e.at(1.7,gauge*side,.16),.14);
                beam("steel",e.at(0,gauge*side,.1),e.at(0,gauge*side,.6),.09);
            }
        }
    }

    /** Siège selon le constructeur : suspente, arceau, assises et repose-pieds. */
    private void chair(Spot p,Look look,int riders,boolean fine){
        float half=look.half();
        Maker m=look.maker;
        boolean curved=m==Maker.LEITNER || m==Maker.POMA || m==Maker.BARTHOLET;
        double grip=look.detachable?.35:.15;
        if(fine)beam("dark",p.at(-grip,0,0),p.at(grip,0,0),look.detachable?.13:.08);
        float[] beam=p.at(-.2,0,-1.55);
        if(curved){
            float[] elbow=p.at(.22,0,-.75);
            beam("light",p.p,elbow,.07);beam("light",elbow,beam,.08);
        }else beam("light",p.p,beam,.06);
        double round=curved?.34:m==Maker.MONTAZ || m==Maker.GMM?.5:.08, tube=look.seats>=6?.07:m==Maker.MONTAZ?.04:.05;
        String frame=m==Maker.MONTAZ?"dark":"light";
        double inner=half*(1-round*.5),outer=half*1.04;
        beam(frame,p.at(-.2,-inner,-1.55),p.at(-.2,inner,-1.55),m==Maker.DOPPELMAYR?.12:tube);
        for(int side=-1;side<=1;side+=2){
            float[] hip=p.at(-.2,outer*side,-1.75-round*.7);
            beam(frame,p.at(-.2,inner*side,-1.55),hip,tube);
            beam(frame,hip,p.at(-.2,outer*side,-3.1),tube);
            beam(frame,p.at(-.25,outer*side,-3.1),p.at(.35,outer*side,-3.1),tube);
        }
        // Assises : damier rouge et noir, rayures crème et marine, ou lattes sombres.
        String[] colors=m==Maker.LEITNER || m==Maker.BARTHOLET?new String[]{"red","dark"}:m==Maker.DOPPELMAYR?new String[]{"white","blue"}:
            m==Maker.POMA?new String[]{"blue","dark"}:new String[]{"dark"};
        int places=fine?look.seats:1;
        double tall=look.seats>=6?.95:.7;
        for(int i=0;i<places;i++){
            double l=half*(i*2./places-1),r=half*((i+1)*2./places-1);
            String low=colors[i%colors.length],high=m==Maker.LEITNER?colors[(i+1)%colors.length]:low;
            float[] back=p.at(-.28,l,-3.02),other=p.at(-.28,r,-3.02),mid=p.at(-.28-.0935,l,-3.02+tall*.55),far=p.at(-.28-.0935,r,-3.02+tall*.55);
            quad(low,p.at(.24,l,-3.1),p.at(.24,r,-3.1),other,back);
            quad(low,back,other,far,mid);
            quad(high,mid,far,p.at(-.45,r,-3.02+tall),p.at(-.45,l,-3.02+tall));
            // Le dossier se voit surtout de derrière.
            quad("dark",p.at(-.33,r,-3.02),p.at(-.33,l,-3.02),p.at(-.5,l,-3.02+tall),p.at(-.5,r,-3.02+tall));
        }
        beam("dark",p.at(0,-half,-3.16),p.at(0,half,-3.16),.1);
        if(fine){
            // Garde-corps, baissé si le siège est occupé. Repose-skis individuels.
            double x=riders>0?.52:.15,z=riders>0?-2.76:-1.65;
            beam("dark",p.at(x,-half*.96,z),p.at(x,half*.96,z),.045);
            for(int i=0;i<look.seats;i++){
                if(m==Maker.MONTAZ && i%2!=0)continue;
                double y=half*((i+.5)*2/look.seats-1),rx=riders>0?x+.08:x+.5,rz=riders>0?z-.95:z-.1;
                beam("steel",p.at(x,y,z),p.at(rx,y,rz),.025);
                beam("steel",p.at(rx,y-.13,rz),p.at(rx,y+.13,rz),.03);
            }
        }
        if(look.bubble){
            // Bulle ouverte, rabattue au-dessus du siège.
            String tint=m==Maker.DOPPELMAYR?"orange":"blue";
            double[][] arc={{-.7,-1.9},{-.65,-1.4},{-.1,-1.17},{.4,-1.33}};
            for(int i=0;i<3;i++)quad(tint,p.at(arc[i][0],-half,arc[i][1]),p.at(arc[i][0],half,arc[i][1]),p.at(arc[i+1][0],half,arc[i+1][1]),p.at(arc[i+1][0],-half,arc[i+1][1]));
        }
        String[] coats={"orange","blue","red"};
        for(int i=0;i<riders;i++){
            Spot x=p.move(0,half*((i+.5)*2/look.seats-1),-2.94);
            beam(coats[(i+riders)%3],x.at(-.1,0,0),x.at(-.16,0,.62),.19);
            beam("dark",x.at(-.16,0,.64),x.at(-.16,0,.9),.13);
            beam("dark",x.at(.1,0,0),x.at(.48,0,-.1),.15);
            beam("dark",x.at(.48,0,-.1),x.at(.5,0,-.68),.1);
            beam("white",x.at(-.35,0,-.76),x.at(1.15,0,-.74),.05);
        }
    }
    private static final double[][] ARCH={{-1,0},{-.96,.5},{-.62,.9},{0,1},{.62,.9},{.96,.5},{1,0}};
    /** Capot de gare : sections {x, demi-largeur, bas, haut} de l'avant à l'arrière. */
    private void hood(String key,Spot m,double[]... sections){
        float[][][] rings=new float[sections.length][7][];
        for(int i=0;i<sections.length;i++)for(int k=0;k<7;k++){
            double[] q=sections[i];
            rings[i][k]=m.at(q[0],q[1]*ARCH[k][0],q[2]+(q[3]-q[2])*ARCH[k][1]);
        }
        for(int i=1;i<rings.length;i++)for(int k=0;k<7;k++)quad(key,rings[i-1][k],rings[i][k],rings[i][(k+1)%7],rings[i-1][(k+1)%7]);
        for(int i:new int[]{0,rings.length-1}){
            double[] q=sections[i];
            float[] o=m.at(q[0],0,q[2]+(q[3]-q[2])*.4);
            for(int k=0;k<7;k++){
                float[] a=rings[i][k],b=rings[i][(k+1)%7];
                if(i==0)mesh(key).triangle(o,a,b);else mesh(key).triangle(o,b,a);
            }
        }
    }
    /** Tronc de pavé entre deux hauteurs, demi-longueur et demi-largeur en bas puis en haut. */
    private void box(String key,Spot m,double low,double high,double ax,double ay,double bx,double by){
        int[][] k={{-1,-1},{1,-1},{1,1},{-1,1}};
        float[][] l=new float[4][],h=new float[4][];
        for(int i=0;i<4;i++){l[i]=m.at(ax*k[i][0],ay*k[i][1],low);h[i]=m.at(bx*k[i][0],by*k[i][1],high);}
        for(int i=0;i<4;i++)quad(key,l[i],l[(i+1)%4],h[(i+1)%4],h[i]);
        quad(key,h[0],h[1],h[2],h[3]);
        quad(key,l[3],l[2],l[1],l[0]);
    }
    private void chairStation(Spot p,Look look,String paint){
        double w=look.gauge();
        if(!look.detachable){
            // Attache fixe : la grande poulie reste visible sous une charpente courte.
            Spot m=p.move(.5,0,0);
            beam("light",m.at(0,0,-2),m.at(0,0,4.5),.42);
            for(int k=0;k<12;k++){
                double a=k*Math.PI/6,b=a+Math.PI/6;
                beam("dark",m.at(w*Math.cos(a),w*Math.sin(a),4.7),m.at(w*Math.cos(b),w*Math.sin(b),4.7),.11);
                if(k%3==0)beam("steel",m.at(0,0,4.7),m.at(w*Math.cos(a),w*Math.sin(a),4.7),.08);
            }
            switch(look.maker){
                case GMM: case LEITNER: case BARTHOLET:
                    hood("dark",m,new double[]{-2.6,1.2,5,5.6},new double[]{-1,2,5,6.5},new double[]{1.6,2,5,6.5},new double[]{3.2,1.3,5,5.7});break;
                case MONTAZ: box(paint,m,5,5.9,2.1,.9,2.1,.9);break;
                default:
                    box("light",m,5,5.4,2.8,1.6,2.8,1.6);
                    box(paint,m,5.4,6.3,2.8,1.6,2.2,1.1);
            }
            return;
        }
        Spot m=p.move(-2,0,0);
        for(double x:new double[]{-3.4,3.4})beam("light",m.at(x,0,-2),m.at(x,0,4.4),.42);
        // Contour blanc où passent les sièges.
        box("light",m,4.2,4.7,6.6,w+.2,6.9,w+.4);
        switch(look.maker){
            case LEITNER:
                // Coque sombre en goutte d'eau.
                hood("dark",m,new double[]{-7.6,1.5,4.9,5.7},new double[]{-6.2,w*.95,4.7,6.8},new double[]{-2,w+.9,4.7,7.6},
                    new double[]{3.5,w+.8,4.7,7.3},new double[]{6.6,w*.8,4.7,6.3},new double[]{7.6,1.2,4.9,5.5});
                break;
            case DOPPELMAYR:
                // Long berceau vitré sous un toit cintré.
                box("dark",m,4.7,5.8,7.4,w+.7,7.4,w+.8);
                hood(paint,m,new double[]{-7.8,w+1,5.8,7.3},new double[]{7.8,w+1,5.8,7.3});
                for(int k=-3;k<=3;k++)for(int side=-1;side<=1;side+=2)beam("light",m.at(k*2.3,side*(w+.82),4.7),m.at(k*2.3,side*(w+.84),5.8),.07);
                break;
            case POMA:
                // Capot clair à bouts ronds et bandeau sombre.
                box("dark",m,4.7,5.3,6.8,w+.5,6.9,w+.6);
                hood("light",m,new double[]{-7.3,w*.7,5.3,6},new double[]{-5.8,w+.7,5.3,6.9},new double[]{5.8,w+.7,5.3,6.9},new double[]{7.3,w*.7,5.3,6});
                break;
            case BARTHOLET:
                // Arêtes tendues, noir et rouge.
                box("dark",m,4.7,6.9,7.6,w+.5,5.6,w*.6);
                for(int side=-1;side<=1;side+=2)beam("red",m.at(-7.4,side*(w+.5),4.85),m.at(7.4,side*(w+.5),4.85),.13);
                break;
            default:
                box("light",m,4.7,5.3,6.9,w+.4,7.2,w+.6);
                box(paint,m,5.3,6.6,7.2,w+.6,5.4,w*.6);
        }
    }
    private void cabin(Spot p,String paint){
        beam("steel",p.at(-.4,0,0),p.at(.4,0,0),.12);
        beam("steel",p.p,p.at(0,0,-1.7),.08);
        // Bas de caisse, bandeau vitré puis toit, chacun plus étroit aux bouts.
        Spot t=p.move(0,0,-1.7);
        box(paint,t,-2.25,-1.35,.8,.72,1.06,.95);
        box("dark",t,-1.35,-.42,1.04,.93,.94,.84);
        box(paint,t,-.42,0,.97,.87,.6,.52);
        for(int side=-1;side<=1;side+=2){
            for(int x=-1;x<=1;x+=2)beam(paint,t.at(x*1.02,side*.91,-1.35),t.at(x*.93,side*.83,-.42),.06);
            beam("steel",t.at(-.5,side,-1.75),t.at(-.5,side,-1.05),.09);
        }
    }
    private void bigCabin(Spot p,String paint){
        Spot t=p.move(0,0,-4.6);
        beam("steel",p.at(-2.4,0,0),p.at(2.4,0,0),.22);
        for(int x=-1;x<=1;x+=2)beam("steel",p.at(x*.5,0,0),t.at(x*1.9,0,0),.12);
        box(paint,t,-3.1,-1.9,3.1,1.5,3.3,1.7);
        box("dark",t,-1.9,-.5,3.28,1.68,3.2,1.6);
        box("light",t,-.5,0,3.3,1.7,2.9,1.3);
        for(int k=-2;k<=2;k++)for(int side=-1;side<=1;side+=2)beam(paint,t.at(k*1.5,side*1.7,-1.9),t.at(k*1.5,side*1.63,-.5),.07);
    }
    private void perch(Spot p,float soil,boolean loaded){
        if(!loaded){
            beam("steel",p.p,p.at(0,0,-2.1),.03);
            beam("dark",p.at(0,0,-2.1),p.at(0,0,-2.25),.2);
            return;
        }
        // Skieur tiré par la perche.
        Spot feet=p.move(-2.6,0,0);
        feet.p[1]=soil+.05f;
        beam("steel",p.p,feet.at(0,0,.85),.03);
        person(feet,Math.abs((int)(p.p[0]*3))%4,false);
        for(double side:new double[]{-.14,.14})beam("white",feet.at(-.75,side,0),feet.at(.85,side,0),.045);
    }
    private void carpet(Line line){
        int steps=Math.max(1,(int)(line.length()/5));
        for(int k=0;k<steps;k++){
            Spot a=line.at(line.length()*k/steps),b=line.at(line.length()*(k+1)/steps);
            float ya=s.soil(a.p[0],a.p[2]),yb=s.soil(b.p[0],b.p[2]);
            if(s.clear(a.p)<=13 || s.clear(b.p)<=13 || Float.isNaN(ya) || Float.isNaN(yb))continue;
            Spot p=a.move(0,0,ya+.22),q=new Spot(up(b.p,yb+.22),a.d);
            quad("dark",p.at(0,-.45,0),p.at(0,.45,0),q.at(0,.45,0),q.at(0,-.45,0));
            for(int side=-1;side<=1;side+=2)beam("light",p.at(0,side*.56,0),q.at(0,side*.56,0),.13);
            if(k%4==1)person(p,k/4%4,false);
        }
    }
    private void station(float[] at,float[] d,Kind kind,Look look,String paint){
        Spot p=new Spot(at,unit(level(d)));
        switch(kind){
            case ROPE: case CARPET: hut(p.move(0,3.2,0),paint);break;
            case DRAG:
                beam("light",p.at(0,0,-2),p.at(0,0,5.4),.2);
                box(paint,p,4.7,5.3,1.5,1.3,1.3,1.1);
                hut(p.move(0,4,0),paint);
                break;
            case CHAIR: case MIXED:
                chairStation(p,look,paint);
                hut(p.move(-2,6.2,0),paint);
                break;
            default:
                double big=kind==Kind.CABLE_CAR?1.35:1;
                Spot m=p.move(-4*big,0,0);
                box("timber",m,-6,3.1*big,8*big,5.6*big,8*big,5.6*big);
                box("dark",m,3.1*big,6.2*big,7.8*big,5.4*big,7.8*big,5.4*big);
                for(int k=-3;k<=3;k++)for(int side=-1;side<=1;side+=2)beam("light",m.at(k*2.5*big,side*5.45*big,3.1*big),m.at(k*2.5*big,side*5.45*big,6.2*big),.1);
                box(paint,m,6.2*big,6.8*big,9*big,6.5*big,9*big,6.5*big);
                box("roofs",m,6.8*big,7.3*big,8.9*big,6.4*big,8.3*big,5.8*big);
        }
    }
    /** Cabane du conducteur. */
    private void hut(Spot p,String paint){
        box("timber",p,-2.5,1.2,1.3,1.1,1.3,1.1);
        box("dark",p,1.2,2,1.26,1.06,1.26,1.06);
        box(paint,p,2,2.2,1.6,1.4,1.6,1.4);
        box("roofs",p,2.2,2.42,1.56,1.36,1.3,1.1);
    }
    private static final String[] COATS={"red","blue","orange","white"};
    private void person(Spot p,int coat,boolean cheer){
        beam("dark",p.at(0,0,-.3),p.at(0,0,.85),.15);
        beam(COATS[coat%4],p.at(0,0,.82),p.at(0,0,1.45),.22);
        beam("timber",p.at(0,0,1.47),p.at(0,0,1.66),.11);
        beam(COATS[(coat+1)%4],p.at(0,0,1.66),p.at(0,0,1.8),.13);
        if(cheer)for(int side=-1;side<=1;side+=2)beam(COATS[coat%4],p.at(0,side*.24,1.38),p.at(0,side*.4,1.95),.06);
    }

    /** Arrivée selon le lieu : portique seul, départ de remontée, ou front de neige avec public et terrasse. */
    void finish(Place place,Frame line,List<Frame> runout,List<Frame> approach,List<float[]> stations,boolean built){
        gantry(place,line);
        if(runout.size()<=4)return;
        Frame end=runout.get(runout.size()-1);
        float[] ahead=level(sub(end.center,runout.get(runout.size()-4).center));
        if(Line.length(ahead)<=.1)return;
        ahead=unit(ahead);
        // Barrières en entonnoir de part et d'autre de la ligne.
        List<Frame> lane=new ArrayList<>();
        if(place!=Place.WILD)lane.addAll(approach);
        lane.addAll(runout);
        String[] colors=place==Place.FRONT?new String[]{"red","white","blue","white"}:new String[]{"orange","white"};
        for(int side=-1;side<=1;side+=2)for(int i=1;i<lane.size();i++){
            float[] a=up(lane.get(i-1).lane(side*1.25),.1),b=up(lane.get(i).lane(side*1.25),.1);
            if(place==Place.WILD && i%3!=0 || s.clear(a)<=10.2 || s.clear(b)<=10.2)continue;
            quad(colors[i/2%colors.length],up(a,.2),up(b,.2),up(b,1.05),up(a,1.05));
            beam("steel",up(a,-.4),up(a,1.15),.035);
        }
        // Matelas au bout de l'aire d'arrêt.
        for(int k=0;k<12;k++)beam(colors[k%colors.length],up(end.lane(-1.2+k*.2),.5),up(end.lane(-1+k*.2),.5),.5);
        int crowd=place==Place.FRONT?46:place==Place.LIFT?14:3;
        for(int n=0;n<crowd;n++){
            int side=n%2==0?-1:1;
            Frame f=lane.get(Math.min(lane.size()-1,(n*7+n/5)%lane.size()));
            float[] p=f.lane(side*(1.34+n/2%3*.11+n%4*.012));
            float y=s.soil(p[0],p[2]);
            if(s.clear(p)<=10.8 || Float.isNaN(y))continue;
            p[1]=y;
            person(new Spot(p,unit(level(sub(add3(line.center,mul(ahead,4)),p)))),n*5/3,n%3==0);
        }
        if(place==Place.WILD)return;
        float[] right=unit(level(end.right));
        int side=spot(end,ahead,right,stations,4,24,15,13)!=null?1:-1;
        float[] p=spot(end,ahead,right,stations,4,24*side,15,13);
        if(p!=null)terrace(new Spot(p,ahead),place==Place.FRONT);
        for(int k=0;k<(place==Place.FRONT?9:3);k++)if((p=spot(end,ahead,right,stations,-16+k*2.2f,-17.5f*side,15,13))!=null)rack(new Spot(p,ahead));
        if(place!=Place.FRONT)return;
        for(int k=0;k<8;k++)if((p=spot(end,ahead,right,stations,6,k*4-14,0,13))!=null){
            beam("light",up(p,-1),up(p,7),.06);
            float[] cloth=add3(p,mul(right,1.1f));
            quad(colors[k%colors.length],up(p,6.8),up(cloth,6.6),up(cloth,3.9),up(p,4));
        }
        // Chalets illustratifs, seulement là où le vrai décor n'est pas connu.
        if(built)return;
        double turn=Math.atan2(ahead[2],ahead[0]);
        int[][] slots={{30,-9},{33,12},{26,-31},{28,33},{52,-22},{55,2},{50,25},{12,-46},{14,48},{74,-10},{72,15}};
        for(int k=0;k<slots.length;k++)if((p=spot(end,ahead,right,stations,slots[k][0],slots[k][1],17,26))!=null)
            s.chalet(p,new float[]{13,16,11,14}[k%4],new float[]{10,12,9}[k%3],(float)(turn+k%3*.14-.14),new float[]{7.5f,10.5f,6,9}[(k*3+1)%4],true);
    }
    /** Point au sol libre de piste et de gare, à peu près au niveau de l'arrivée. */
    private float[] spot(Frame end,float[] ahead,float[] right,List<float[]> stations,float along,float aside,float room,float drop){
        float[] p=add3(add3(end.center,mul(ahead,along)),mul(right,aside));
        if(s.clear(p)<=room)return null;
        for(float[] q:stations)if(flat(q,p)<room+9)return null;
        float y=s.soil(p[0],p[2]);
        if(Float.isNaN(y) || Math.abs(y-end.center[1])>=drop)return null;
        p[1]=y;
        return p;
    }
    private void band(String key,Frame f,double a,double b,double low,double high){quad(key,up(f.lane(a),low),up(f.lane(b),low),up(f.lane(b),high),up(f.lane(a),high));}
    private void gantry(Place place,Frame f){
        if(s.length<=45)return;
        for(int side=-1;side<=1;side+=2){
            float[] foot=f.lane(side*.99);
            if(place==Place.WILD)beam("timber",up(foot,-.5),up(foot,4.5),.13);
            else if(place==Place.LIFT){beam("light",up(foot,-.5),up(foot,4.7),.2);beam("red",foot,up(foot,1.5),.27);}
            else{beam("dark",foot,up(foot,4.85),.18);beam("red",foot,up(foot,1.6),.24);}
        }
        if(place==Place.WILD){
            band("red",f,-.99,.99,3.7,4.4);
            band("white",f,-.99,.99,3.52,3.7);
        }else if(place==Place.LIFT){
            band("red",f,-.99,-.5,3.7,4.6);band("white",f,-.5,.5,3.7,4.6);band("red",f,.5,.99,3.7,4.6);
            for(int k=0;k<10;k+=2){
                // Un centimètre devant le fond blanc, sinon les damiers clignotent.
                Frame near=new Frame(add3(f.center,mul(cross(unit(f.right),UP),.01f)),f.right),behind=new Frame(add3(f.center,mul(cross(unit(f.right),UP),-.01f)),f.right);
                for(Frame g:new Frame[]{near,behind}){band("dark",g,-.5+k*.1,-.4+k*.1,3.7,4.15);band("dark",g,-.4+k*.1,-.3+k*.1,4.15,4.6);}
            }
        }else for(int column=0;column<36;column++)for(int row=0;row<2;row++){
            double x=column*.055-.99,low=3.85+row*.495;
            band((row+column)%2==0?"dark":"white",f,x,x+.055,low,low+.495);
        }
    }
    private void terrace(Spot p,boolean large){
        double wide=large?8:4;
        box("timber",p,-4.3,.7,wide,4.5,wide,4.5);
        for(int i=0;i<(large?6:2);i++){
            Spot q=p.move(i%3*4.6-(large?4.6:2),i<3?-2:2,.7);
            beam("steel",q.p,q.at(0,0,2.5),.05);
            box(i%2==0?"orange":"red",q,2.15,2.65,1.5,1.5,.08,.08);
            beam("timber",q.at(0,0,.72),q.at(0,0,.8),.5);
            person(new Spot(q.at(.9,0,0),mul(q.d,-1)),i,false);
            person(q.move(-.9,0,0),i+2,false);
        }
    }
    private void rack(Spot p){
        beam("timber",p.at(-1,0,.9),p.at(1,0,.9),.05);
        for(int side=-1;side<=1;side+=2)beam("timber",p.at(side,0,-.4),p.at(side,0,.95),.05);
        for(int k=0;k<5;k++){
            double x=k*.38-.76;
            beam(COATS[(k+(int)Math.abs(p.p[0]))%4],p.at(x,-.22,0),p.at(x,.088,1.75),.05);
        }
    }
}
