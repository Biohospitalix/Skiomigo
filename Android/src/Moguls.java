package fr.jgrosjean.skiomigo;

/** Champ de bosses en quinconce, plus grosses quand la pente se raidit. Portage de SkiMoguls. */
final class Moguls {
    static final double PITCH=10, BREADTH=6, STEP=5;
    interface Grade {double at(double d);}
    private final double[] size;
    Moguls(double length,Grade grade){
        int n=(int)(length/STEP)+2;
        double[] raw=new double[n];
        for(int i=0;i<n;i++){
            double d=i*STEP,g=grade.at(d);
            // Ni au portillon ni sur la ligne d'arrivée, ni sur un replat.
            raw[i]=(.26+.7*smooth(.18,.5,g))*smooth(.08,.2,g)*smooth(18,55,d)*smooth(12,45,length-d);
        }
        size=new double[n];
        for(int i=0;i<n;i++){
            int a=Math.max(0,i-3),b=Math.min(n-1,i+3);
            double sum=0;
            for(int j=a;j<=b;j++)sum+=raw[j];
            size[i]=sum/(b-a+1);
        }
    }
    static double smooth(double a,double b,double x){
        double t=Math.max(0,Math.min(1,(x-a)/(b-a)));
        return t*t*(3-2*t);
    }
    /** Hauteur d'une bosse entre le creux et la crête, à cette distance. */
    double size(double d){
        double t=Math.max(0,Math.min(size.length-1,d/STEP));
        int i=Math.min(size.length-2,(int)t);
        return size[i]+(size[i+1]-size[i])*(t-i);
    }
    /** Écrit la hauteur de neige en mètres et la position, de 0 (creux) à 1 (crête). Renvoie la hauteur. */
    double height(double d,double lane,double[] out){
        double big=size(d),x=lane*9;
        if(!(big>.001 && Math.abs(x)<10)){if(out!=null)out[0]=out[1]=0;return 0;}
        // Déformées pour n'avoir ni ligne droite ni bosses jumelles.
        double u=d/PITCH+.13*Math.sin(d*.071+x*.23)+.07*Math.sin(x*.51-d*.043);
        double v=x/BREADTH+.12*Math.sin(d*.113+1.7)+.08*Math.sin(d*.047-x*.19);
        double c=.5+.5*Math.cos(2*Math.PI*u)*Math.cos(2*Math.PI*v),crest=c*c*(1.6-.6*c);
        double uneven=.82+.18*Math.sin(d*.19+x*.37+2*Math.sin(d*.031)),rise=big*uneven*crest*(1-smooth(7.4,10,Math.abs(x)));
        if(out!=null){out[0]=rise;out[1]=crest;}
        return rise;
    }
}
