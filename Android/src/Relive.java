package fr.jgrosjean.skiomigo;

import java.util.*;

/** Une descente enregistrée au GPS, posée sur la piste du jeu. Portage de SkiRelive.
 *  L'axe est la trace lissée, ramenée sur la piste du plan quand elle en est proche. Ce que le lissage
 *  enlève reste : ce sont les virages, montrés comme un écart à l'axe. */
final class Relive {
    /** Piste traversée à partir de `from` mètres. */
    static final class Stretch {
        final double from;
        final String name,difficulty;
        Stretch(double from,String name,String difficulty){this.from=from;this.name=name;this.difficulty=difficulty;}
    }
    static final class State {double distance,lane,lateral,turning,speed,altitude;/** Millisecondes. */double date;}
    private static final class Key {double time,distance,lane,speed,date,altitude;}

    final Slope course;
    final List<Stretch> stretches;
    private final Key[] keys;

    /** Durée à vitesse réelle. Les arrêts sont raccourcis. */
    double duration(){return keys[keys.length-1].time;}
    /** Dénivelé du GPS, comme dans le Journal. */
    double drop(){return Math.max(0,keys[0].altitude-keys[keys.length-1].altitude);}
    private double length(int i){return (i+1<stretches.size()?stretches.get(i+1).from:course.length)-stretches.get(i).from;}
    String title(){
        int best=0;
        for(int i=1;i<stretches.size();i++)if(length(i)>length(best))best=i;
        return stretches.isEmpty()?"":stretches.get(best).name;
    }

    private static final class V {
        final double x,y;
        V(double x,double y){this.x=x;this.y=y;}
        V add(V o){return new V(x+o.x,y+o.y);}
        V sub(V o){return new V(x-o.x,y-o.y);}
        V mul(double k){return new V(x*k,y*k);}
        double dot(V o){return x*o.x+y*o.y;}
        double size(){return Math.sqrt(x*x+y*y);}
        V unit(){double s=size();return s>.001?new V(x/s,y/s):new V(0,1);}
    }
    private static double distance(double[] a,double[] b){
        double r=Math.PI/180,s=Math.sin((b[0]-a[0])*r/2),t=Math.sin((b[1]-a[1])*r/2);
        return 12742000*Math.asin(Math.sqrt(Math.min(1,Math.max(0,s*s+Math.cos(a[0]*r)*Math.cos(b[0]*r)*t*t))));
    }

    /** `all` : latitude, longitude, altitude, vitesse, millisecondes, pour la seule descente. Nul si elle ne peut pas être montrée. */
    static Relive of(double[][] all,List<String> names,List<String> colors,List<double[]> plan,Relief.Atlas atlas){
        if(all.length<9)return null;
        // Un trou dans l'enregistrement ne s'invente pas : garder la plus longue partie continue.
        int from=0,to=0,start=0;
        double most=-1,extent=0;
        for(int i=1;i<=all.length;i++){
            boolean cut=i==all.length || all[i][4]-all[i-1][4]>30000 || all[i][4]<=all[i-1][4] || distance(all[i-1],all[i])>250;
            if(!cut){extent+=distance(all[i-1],all[i]);continue;}
            if(extent>most){most=extent;from=start;to=i;}
            start=i;extent=0;
        }
        if(to-from<8)return null;
        double[][] points=Arrays.copyOfRange(all,from,to);
        double[] origin=points[0];
        double east=111320*Math.cos(origin[0]*Math.PI/180),north=110540;
        V[] fixes=new V[points.length];
        for(int i=0;i<fixes.length;i++)fixes[i]=new V((points[i][1]-origin[1])*east,(points[i][0]-origin[0])*north);

        // Axe : points espacés de 4 m, sans le tremblement du GPS à l'arrêt.
        List<V> nodes=new ArrayList<>();
        nodes.add(fixes[0]);
        for(int i=1;i<fixes.length;i++)if(points[i][3]>=.8 && fixes[i].sub(nodes.get(nodes.size()-1)).size()>4)nodes.add(fixes[i]);
        V[] path=resample(nodes.toArray(new V[0]),4);
        if(path.length<=12)return null;
        V[] flow=smooth(path,6);
        // Décalage vers l'axe de la piste du plan.
        double lowX=1e18,lowY=1e18,highX=-1e18,highY=-1e18;
        for(V p:path){lowX=Math.min(lowX,p.x);lowY=Math.min(lowY,p.y);highX=Math.max(highX,p.x);highY=Math.max(highY,p.y);}
        lowX-=60;lowY-=60;highX+=60;highY+=60;
        List<V[]> lines=new ArrayList<>();
        List<Integer> owner=new ArrayList<>();
        for(int k=0;k<plan.size();k++){
            double[] c=plan.get(k);
            V[] line=new V[c.length/2];
            boolean close=false;
            for(int i=0;i<line.length;i++){
                line[i]=new V((c[2*i+1]-origin[1])*east,(c[2*i]-origin[0])*north);
                V b=line[i],a=i==0?b:line[i-1];
                close|=Math.min(a.x,b.x)<highX && Math.max(a.x,b.x)>lowX && Math.min(a.y,b.y)<highY && Math.max(a.y,b.y)>lowY;
            }
            if(line.length>1 && close){lines.add(line);owner.add(k);}
        }
        int n=flow.length,last=-1;
        int[] found=new int[n];
        V[] pulls=new V[n];
        for(int i=0;i<n;i++){
            V way=flow[Math.min(i+2,n-1)].sub(flow[Math.max(0,i-2)]).unit(),best=null;
            double score=Double.POSITIVE_INFINITY;
            int line=-1;
            for(int k=0;k<lines.size();k++){
                V pull=pull(flow[i],way,lines.get(k));
                if(pull==null)continue;
                // Rester sur la piste en cours plutôt que sauter à sa voisine.
                double s=pull.size()-(k==last?12:0);
                if(s<score){score=s;line=k;best=pull;}
            }
            last=line;found[i]=line;pulls[i]=best==null?new V(0,0):best;
        }
        V[] shift=smooth(pulls,9),moved=new V[n];
        for(int i=0;i<n;i++)moved[i]=flow[i].add(shift[i]);
        V[] axis=smooth(moved,3),spine=resample(axis,8);
        int count=spine.length;
        if(count<=5)return null;

        // Altitudes du relief du jeu : le baromètre dérive, le terrain non.
        Relief dem=new Relief(atlas,origin[0],origin[1]);
        double[] heights=new double[count],track=new double[3*count];
        for(int i=0;i<count;i++)heights[i]=dem.height(spine[i].x,-spine[i].y);
        for(int i=0;i<count;i++){
            double sum=0;
            int known=0;
            for(int k=Math.max(0,i-1);k<=Math.min(count-1,i+1);k++)if(!Double.isNaN(heights[k])){sum+=heights[k];known++;}
            track[3*i]=origin[0]+spine[i].y/north;track[3*i+1]=origin[1]+spine[i].x/east;
            track[3*i+2]=known==0?points[(int)((double)i/(count-1)*(points.length-1))][2]:sum/known;
        }
        List<Stretch> all_=new ArrayList<>(),kept=new ArrayList<>(),names_=new ArrayList<>();
        for(int i=0;i<n;i++){
            int k=found[i]<0?-1:owner.get(found[i]);
            String name=k<0?"":names.get(k);
            if(all_.isEmpty() || !all_.get(all_.size()-1).name.equals(name))all_.add(new Stretch((double)i/(n-1),name,k<0?"other":Groom.Plan.level(colors.get(k))));
        }
        // Une piste effleurée à un croisement n'est pas une piste descendue.
        for(int i=0;i<all_.size();i++)if((i+1<all_.size()?all_.get(i+1).from:1)-all_.get(i).from>40./(4*n))kept.add(all_.get(i));
        for(Stretch s:kept)if(names_.isEmpty() || !names_.get(names_.size()-1).name.equals(s.name))names_.add(s);
        Stretch main=null;
        for(Stretch s:names_)if(main==null || main.name.isEmpty() || !s.name.isEmpty() && main.difficulty.equals("other"))main=s;
        Slope course=Slope.of(track,true,main==null?"other":main.difficulty,false,Slope.Event.FREE,false,null,false);
        if(course==null || course.east.length!=count || course.length<=40)return null;
        List<Stretch> stretches=new ArrayList<>();
        for(Stretch s:names_)stretches.add(new Stretch(stretches.isEmpty()?0:s.from*course.length,s.name,s.difficulty));

        // Chaque relevé retrouve sa place le long de l'axe, sans jamais reculer.
        double[] marks=new double[n],along=new double[points.length],side=new double[points.length];
        for(int i=1;i<n;i++)marks[i]=marks[i-1]+axis[i].sub(axis[i-1]).size();
        int at=0;
        for(int j=0;j<fixes.length;j++){
            V p=fixes[j];
            double gap=Double.POSITIVE_INFINITY,share=0;
            int node=at;
            for(int k=Math.max(0,at-3);k<Math.min(n-1,at+70);k++){
                V a=flow[k],b=flow[k+1].sub(a);
                double t=Math.max(0,Math.min(1,p.sub(a).dot(b)/Math.max(.01,b.dot(b))));
                // Préférer l'endroit attendu quand la trace se croise.
                double g=p.sub(a).sub(b.mul(t)).size()+.02*Math.abs(k-at);
                if(g<gap){gap=g;node=k;share=t;}
            }
            at=node;
            V way=flow[Math.min(at+3,n-1)].sub(flow[Math.max(0,at-2)]).unit(),right=new V(way.y,-way.x);
            V foot=flow[at].add(flow[at+1].sub(flow[at]).mul(share));
            double turn=Math.max(-6.5,Math.min(6.5,p.sub(foot).dot(right))),drift=Math.max(-3,Math.min(3,-shift[at].dot(right)));
            side[j]=Math.max(-.9,Math.min(.9,(turn+drift)/9));
            // De l'axe lissé aux sommets de la course, dans les mêmes proportions.
            double reach=marks[at]+(marks[at+1]-marks[at])*share,place=reach/marks[n-1]*(count-1);
            int i=Math.min(count-2,(int)place);
            along[j]=Math.max(j==0?0:along[j-1],course.distance[i]+(course.distance[i+1]-course.distance[i])*(place-i));
        }
        // À l'arrêt, le GPS tremble mais le skieur ne bouge pas.
        for(int i=0;i<points.length;){
            int end=i;
            while(end+1<points.length && points[i][3]<.8 && points[end+1][3]<.8)end++;
            if(end>i){
                double middle=0,place=0;
                for(int k=i;k<=end;k++){middle+=side[k];place+=along[k];}
                for(int k=i;k<=end;k++){side[k]=middle/(end-i+1);along[k]=place/(end-i+1);}
            }
            i=end+1;
        }
        // La vitesse du GPS est plus régulière que ses positions : elle donne le rythme, les positions corrigent la dérive.
        double[] pace=new double[points.length],film=new double[points.length];
        for(int i=1;i<points.length;i++){
            double dt=(points[i][4]-points[i-1][4])/1000;
            pace[i]=pace[i-1]+(points[i][3]+points[i-1][3])/2*dt;
            film[i]=film[i-1]+dt*(points[i][3]<.8 && points[i-1][3]<.8?.1:1);
        }
        Key[] keys=new Key[points.length];
        for(int i=0;i<keys.length;i++){
            double sum=0,weight=0,line=0,total=0;
            for(int k=Math.max(0,i-12);k<=Math.min(points.length-1,i+12);k++){
                double gap=film[k]-film[i],w=Math.exp(-gap*gap/18),fine=Math.exp(-gap*gap/.9);
                sum+=w*(along[k]-pace[k]);weight+=w;
                line+=fine*side[k];total+=fine;
            }
            Key key=keys[i]=new Key();
            key.time=film[i];key.distance=Math.min(course.length,Math.max(i==0?0:keys[i-1].distance,pace[i]+sum/weight));
            key.lane=line/total;key.speed=points[i][3];key.date=points[i][4];key.altitude=points[i][2];
        }
        return new Relive(course,stretches,keys);
    }
    private Relive(Slope course,List<Stretch> stretches,Key[] keys){this.course=course;this.stretches=stretches;this.keys=keys;}

    private double value(int i,boolean lane){return lane?keys[i].lane:keys[i].distance;}
    private double rate(int k,boolean lane){
        int p=Math.max(0,k-1),n=Math.min(keys.length-1,k+1);
        return (value(n,lane)-value(p,lane))/Math.max(.001,keys[n].time-keys[p].time);
    }
    /** État à cet instant du film, en secondes. */
    State state(double wanted){
        double time=Math.max(0,Math.min(duration(),wanted));
        int low=0,high=keys.length-1;
        while(low<high){int mid=(low+high+1)/2;if(keys[mid].time<=time)low=mid;else high=mid-1;}
        int i=Math.min(keys.length-2,low);
        Key a=keys[i],b=keys[i+1];
        double span=Math.max(.001,b.time-a.time),t=(time-a.time)/span;
        State s=new State();
        // Hermite : position, vitesse et accélération continues à l'œil.
        for(int k=0;k<2;k++){
            boolean lane=k==1;
            double y0=value(i,lane),chord=(value(i+1,lane)-y0)/span,m0=rate(i,lane),m1=rate(i+1,lane);
            // Le skieur ne recule jamais entre deux relevés.
            if(!lane){m0=Math.max(0,Math.min(m0,3*chord));m1=Math.max(0,Math.min(m1,3*chord));}
            double c=3*chord-2*m0-m1,e=m0+m1-2*chord,y=y0+span*t*(m0+t*(c+t*e));
            if(lane){s.lane=y;s.lateral=m0+t*(2*c+3*t*e);s.turning=(2*c+6*t*e)/span;}else s.distance=y;
        }
        s.speed=a.speed+(b.speed-a.speed)*t;s.date=a.date+(b.date-a.date)*t;s.altitude=a.altitude+(b.altitude-a.altitude)*t;
        return s;
    }
    void show(Descent round,double time,boolean playing){
        State s=state(time);
        round.event=Slope.Event.FREE;
        round.show(course,s.distance,s.lane,s.lateral,s.turning,s.speed,time,playing);
    }
    /** Rang de la piste traversée à cette distance, ou -1. */
    int stretch(double distance){
        int found=-1;
        for(int i=0;i<stretches.size();i++)if(stretches.get(i).from<=distance)found=i;
        return found;
    }
    /** Passage le plus rapide de cette durée. */
    double highlight(double seconds){
        double best=-1,start=0;
        for(double s=0;s<=Math.max(0,duration()-seconds);s++){
            double speed=0;
            for(double k=0;k<Math.min(seconds,duration());k++)speed+=state(s+k).speed;
            if(speed>best+.01){best=speed;start=s;}
        }
        return start;
    }

    /** Écart vers le tracé le plus proche à moins de 40 m, s'il va dans le même sens. */
    private static V pull(V p,V way,V[] line){
        double best=40;
        V result=null;
        for(int i=1;i<line.length;i++){
            V a=line[i-1],b=line[i].sub(a);
            double t=Math.max(0,Math.min(1,p.sub(a).dot(b)/Math.max(.01,b.dot(b))));
            V gap=a.add(b.mul(t)).sub(p);
            if(!(gap.size()<best) || !(Math.abs(b.unit().dot(way))>.6))continue;
            best=gap.size();
            // En travers seulement : au bout d'une piste, ne pas tirer en arrière.
            V right=new V(way.y,-way.x);
            result=right.mul(gap.dot(right));
        }
        return result;
    }
    private static V[] resample(V[] line,double step){
        double[] marks=new double[line.length];
        for(int i=1;i<line.length;i++)marks[i]=marks[i-1]+line[i].sub(line[i-1]).size();
        double total=marks[line.length-1];
        if(!(total>step))return line;
        int n=Math.max(1,(int)Math.floor(total/step+.5)),k=0;
        V[] out=new V[n+1];
        for(int i=0;i<=n;i++){
            double d=i*(total/n);
            while(k<line.length-2 && marks[k+1]<d)k++;
            double span=marks[k+1]-marks[k];
            out[i]=line[k].add(line[k+1].sub(line[k]).mul(span>0?Math.min(1,(d-marks[k])/span):0));
        }
        return out;
    }
    /** Lissage gaussien. Les bouts sont prolongés par symétrie pour ne pas raccourcir. */
    private static V[] smooth(V[] line,double radius){
        int reach=(int)(radius*2.5),n=line.length;
        V[] out=new V[n];
        for(int i=0;i<n;i++){
            double x=0,y=0,weight=0;
            for(int k=-reach;k<=reach;k++){
                int j=i+k;
                V p=j<0?line[0].mul(2).sub(line[Math.min(n-1,-j)]):j>=n?line[n-1].mul(2).sub(line[Math.max(0,2*n-2-j)]):line[j];
                double w=Math.exp(-(k*k)/(2*radius*radius));
                x+=p.x*w;y+=p.y*w;weight+=w;
            }
            out[i]=new V(x/weight,y/weight);
        }
        return out;
    }
}
