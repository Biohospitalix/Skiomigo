package fr.jgrosjean.skiomigo;

/** Musique et bruits de neige calculés sur le téléphone. Portage de SkiMusic et SnowVoice. */
final class Sound {
    private static final int[][] LEAD={
        {69,0,76,74,-1,72,74,76},{77,-1,76,72,-1,69,72,74},{76,0,79,76,-1,74,72,74},{74,-1,71,67,-1,71,74,-1},
        {69,0,76,74,-1,72,74,76},{77,-1,79,81,-1,79,77,76},{74,0,79,77,-1,76,74,71},{76,-1,-1,0,68,71,76,0},
        {81,-1,77,72,77,-1,81,-1},{83,-1,79,74,79,-1,83,-1},{84,83,81,76,81,-1,84,-1},{83,81,79,76,-1,74,72,-1},
        {81,-1,77,72,77,-1,81,-1},{83,-1,79,83,86,-1,83,-1},{88,-1,86,83,80,-1,83,86},{88,-1,-1,0,76,74,72,71}};
    private static final int[] BASS={45,41,48,43,45,41,43,40,41,43,45,45,41,43,40,40};
    private static final int[][] NOTES={{57,60,64},{57,60,65},{55,60,64},{55,59,62},{57,60,64},{57,60,65},{55,59,62},{56,59,64},
        {57,60,65},{55,59,62},{57,60,64},{57,60,64},{57,60,65},{55,59,62},{56,59,64},{56,59,64}};
    private interface Wave {double at(double t);}

    static final class Music {
        private final double rate;
        private final float[] out;
        private int seed=90210;
        private Music(double rate){this.rate=rate;out=new float[(int)Math.round(128*(30/144.)*rate)];}
        private static double pitch(int note){return 440*Math.pow(2,(note-69)/12.);}
        private void play(double start,double length,Wave body){
            int from=(int)(start*rate),count=(int)(length*rate);
            for(int i=0;i<count;i++)out[(from+i)%out.length]+=(float)body.at(i/rate);
        }
        private void pulse(double start,double length,int note,double width,double level,double decay,double vibrato){
            double f=pitch(note);
            play(start,length,t->{
                double phase=f*t+(t>.12?vibrato*Math.sin(2*Math.PI*5.6*t):0), x=phase-Math.floor(phase), edge=Math.min(.24,f*3.2/rate);
                double up=Math.min(1,x/edge),down=Math.min(1,Math.max(0,(x-width)/edge)),wave=2*(up-down)-2*width;
                return wave*level*Math.min(1,t/.003)*Math.min(1,(length-t)/.012)*Math.exp(-decay*t);
            });
        }
        private double noise(){
            seed=seed*1664525+1013904223;
            return (seed>>>8)/8388608.-1;
        }
        static float[] render(double rate){
            Music m=new Music(rate);
            double eighth=30/144.;
            for(int bar=0;bar<16;bar++){
                double at=bar*8*eighth;
                int[] line=LEAD[bar],notes=NOTES[bar];
                for(int i=0;i<8;i++)if(line[i]>0){
                    int held=1;
                    while(i+held<8 && line[i+held]==-1)held++;
                    double length=held*eighth*.94;
                    m.pulse(at+i*eighth,length,line[i],.25,.115,1.3,held>1?.035:0);
                    m.pulse(at+(i+1.5)*eighth,length*.8,line[i],.125,.032,2.4,0);
                }
                for(int i=0;i<16;i++)m.pulse(at+i*eighth/2,eighth*.42,notes[i%4==0?0:i%4==2?2:1]+(i%8>3?12:0),.5,.028,9,0);
                for(int i=0;i<8;i++){
                    double f=pitch(BASS[bar]+(i%2==1?12:0)),length=eighth*.86;
                    m.play(at+i*eighth,length,t->(4*Math.abs(f*t-Math.floor(f*t)-.5)-1)*.2*Math.min(1,t/.004)*Math.min(1,(length-t)/.015));
                }
                for(int beat=0;beat<4;beat++){
                    double start=at+beat*2*eighth;
                    m.play(start,.16,t->Math.sin(2*Math.PI*(48*t+7.5*(1-Math.exp(-t*28))))*.34*Math.exp(-t*17)*Math.min(1,t/.002));
                    if(beat%2==1)m.play(start,.15,t->(m.noise()*.13+Math.sin(2*Math.PI*185*t)*.09)*Math.exp(-t*24)*Math.min(1,t/.001));
                    double[] last={0};
                    m.play(start+eighth,.05,t->{double n=m.noise(),v=(n-last[0])*.045*Math.exp(-t*75);last[0]=n;return v;});
                }
                if(bar%8==7)for(int i=0;i<4;i++){
                    double level=.07+.02*i;
                    m.play(at+(6+i*.5)*eighth,.09,t->m.noise()*level*Math.exp(-t*34));
                }
            }
            return m.out;
        }
    }

    /** Un échantillon à la fois, sur le fil audio. */
    static final class Snow {
        volatile float wind,glide,carve,scrape,tone,thud;
        /** Dameuse : régime et charge du moteur. */
        volatile float motor,strain;
        volatile int chimes,thuds,falls;
        private final float rate;
        private int seed=20261,seenChimes,seenThuds,seenFalls;
        private float sWind,sGlide,sCarve,sScrape,gust,flutter,grain,grit,phase,chime,boom,boomPhase,tumble,knock,sMotor,sStrain,crank;
        private final Band air=new Band(),sole=new Band(),crisp=new Band(),crunch=new Band(),plough=new Band(),puff=new Band();
        private static final class Band {
            float low,mid;
            float next(float x,float f,float q){low+=f*mid;mid+=f*(x-low-q*mid);return mid;}
        }
        Snow(float rate){this.rate=rate;}
        private float noise(){
            seed=seed*1664525+1013904223;
            return (seed>>>8)/8388608f-1;
        }
        private static float sin(double turns){return (float)Math.sin(2*Math.PI*turns);}
        /** Six cylindres : grondement grave, plus dur quand le moteur peine. */
        private float diesel(float n){
            sMotor+=(motor-sMotor)*.00009f;sStrain+=(strain-sStrain)*.00015f;
            if(sMotor<=.001f)return 0;
            crank+=(21+34*sMotor)/rate;
            // Deux tours : les harmoniques en 1,5 restent continues.
            if(crank>2)crank-=2;
            double a=2*Math.PI*crank;
            double pulse=Math.sin(a*3)+.55*Math.sin(a*6+.7)+.35*Math.sin(a*1.5)+.28*Math.sin(a*9+1.9)+.16*Math.sin(a*12);
            return (float)pulse*(.055f+.075f*sStrain)*(.9f+.1f*n);
        }
        float next(){
            if(chimes!=seenChimes){seenChimes=chimes;chime=.17f;phase=0;}
            if(thuds!=seenThuds){seenThuds=thuds;boom=Math.max(boom,thud);boomPhase=0;}
            if(falls!=seenFalls){seenFalls=falls;tumble=1;knock=0;boom=.9f;boomPhase=0;}
            sWind+=(wind-sWind)*.0002f;sGlide+=(glide-sGlide)*.0008f;sCarve+=(carve-sCarve)*.0012f;sScrape+=(scrape-sScrape)*.0012f;
            float n=noise(),k=(float)(2*Math.PI)/rate;
            gust+=.23f/rate;if(gust>1)gust--;
            float wind=air.next(n,k*(260+520*sWind),.9f)*sWind*(.5f+.12f*sin(gust));
            flutter+=(noise()-flutter)*.0016f;
            float glide=sole.next(n,k*(1250+900*sGlide),1.1f)*sGlide*(.3f+3.4f*Math.abs(flutter));
            if(Math.abs(noise())>1-.011f*(.25f+sCarve))grain=.45f+.55f*Math.abs(noise());
            grain*=.9935f;
            grit+=(grain-grit)*.06f;
            float carve=(crisp.next(n,k*4300,.75f)*.5f+crunch.next(n,k*2300,.6f)*.65f)*sCarve*(.07f+.66f*grit);
            float scrape=plough.next(n,k*880,.7f)*sScrape*(.26f+.52f*grit);
            boom*=.99983f;
            boomPhase+=(52+46*boom)/rate;if(boomPhase>1)boomPhase--;
            float hit=sin(boomPhase)*boom*boom*.5f;
            if(tumble>0){
                tumble=Math.max(0,tumble-1/(2*rate));
                knock+=1/rate;
                if(knock>.27f+.2f*(1-tumble) && tumble>.25f){knock=0;boom=Math.max(boom,.75f*tumble);boomPhase=0;}
            }
            hit+=puff.next(n,k*(620+500*tumble),.9f)*(boom*boom*.75f+tumble*tumble*.8f);
            phase+=tone/rate;if(phase>1)phase--;
            chime*=.99985f;
            float sum=wind+glide+carve+scrape+hit+sin(phase)*chime+diesel(n);
            return sum/(1+Math.abs(sum)*.45f);
        }
    }
}
