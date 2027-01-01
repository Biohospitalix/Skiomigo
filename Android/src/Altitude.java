package fr.jgrosjean.skiomigo;

/** Baromètre recalé lentement sur le GPS, ou GPS seul. Même logique que AltitudeFilter sur iPhone.
 *  Au départ, attendre 30 s une altitude fiable, puis enregistrer une altitude provisoire
 *  plutôt que de perdre la sortie. La trace est recalée dès que possible. */
final class Altitude {
    static final double PATIENCE=30;
    private double offset=Double.NaN;
    private boolean provisional;
    /** Correction à appliquer aux points déjà enregistrés après le dernier appel. */
    double shift;

    /** NaN : relevé à ignorer. Une précision négative signifie inconnue. */
    double value(double gps,double accuracy,double relative,double previous,double waited){
        shift=0;
        boolean first=Double.isNaN(previous), baro=Double.isFinite(relative), reliable=accuracy>=0 && accuracy<=30;
        if(first){
            if(!reliable && waited<PATIENCE)return Double.NaN;
            provisional=!reliable;
        }
        if(provisional){
            if(baro && Double.isNaN(offset))offset=(first?gps:previous)-relative;
            double held=baro?offset+relative:first?gps:previous;
            if(!reliable)return held;
            provisional=false;
            offset=baro?gps-relative:Double.NaN;
            shift=gps-held;
            return gps;
        }
        double fallback=accuracy<0 && !first?previous:gps;
        if(!baro)return fallback;
        if(accuracy>0 && accuracy<30){
            double measured=gps-relative;
            offset=Double.isNaN(offset)?measured:offset+(measured-offset)*.005;
        }
        return Double.isNaN(offset)?fallback:offset+relative;
    }
}
