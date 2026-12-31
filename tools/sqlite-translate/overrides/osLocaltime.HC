//override osLocaltime c880a57aed9dcc40
I32 osLocaltime(I64 *t, Ctm *pTm)
{//Unix seconds (UTC) to local time, for the 'localtime' modifier. The original asks the C
  //library. CalicOS keeps a zone and a summer time rule in Settings > Date and time; this is
  //the same rule as NetTimeLocal() (Network/NetTime.HC), which is only there with the network
  //loaded. A change there has to be made here too.
  I64 local,days,secs,era,doe,yoe,y,mp,m,d,leap,summer,start,end,i,first,wday;
  if (sqlite3Config.bLocaltimeFault) { //set by the original's tests
    if (sqlite3Config.xAltLocaltime) {
      return sqlite3Config.xAltLocaltime(t,pTm)!=0;
    }
    return 1;
  }
  local=*t+SetNum("time_zone",-300,-720,840)*60;
  summer=SetNum("summer_time",1,0,1);
  for (i=0;i<2;i++) { //a second time if summer time added an hour
    days=local/86400;
    secs=local%86400;
    if (secs<0) {
      secs+=86400;
      days--;
    }
    //days since 1.1.1970 to year, month and day; years run from March here
    era=days+719468;
    if (era>=0)
      era=era/146097;
    else
      era=(era-146096)/146097;
    doe=days+719468-era*146097;
    yoe=(doe-doe/1460+doe/36524-doe/146096)/365;
    y=yoe+era*400;
    d=doe-(365*yoe+yoe/4-yoe/100);	//day of the year, from 1 March
    mp=(5*d+2)/153;
    d=d-(153*mp+2)/5+1;
    if (mp<10)
      m=mp+3;
    else {
      m=mp-9;
      y++;
    }
    leap=y%4==0;
    if (y%100==0 && y%400!=0)
      leap=0;
    if (!summer)
      i=2;
    else if (!i) {
      //US rules: from the second Sunday of March 2:00 to the first Sunday of November 2:00.
      //'first' is the day number of 1 March of year y; 1 November is 245 days later.
      first=y/400*146097+(y%400)*365+(y%400)/4-(y%400)/100-719468;
      wday=(first+4)%7;
      if (wday<0)
	wday+=7;
      start=(first+(7-wday)%7+7)*86400+2*3600;	//in standard time
      wday=(first+245+4)%7;
      if (wday<0)
	wday+=7;
      end=(first+245+(7-wday)%7)*86400+1*3600;	//2:00 summer time is 1:00 standard time
      if (local>=start && local<end)
	local+=3600;
      else
	i=2;
    }
  }
  MemSet(pTm,0,sizeof(Ctm));
  pTm->tm_year=y-1900;
  pTm->tm_mon=m-1;
  pTm->tm_mday=d;
  pTm->tm_hour=secs/3600;
  pTm->tm_min=secs/60%60;
  pTm->tm_sec=secs%60;
  wday=(days+4)%7;
  if (wday<0)
    wday+=7;
  pTm->tm_wday=wday;
  if (m>2)
    mp=(153*(m-3)+2)/5+59+leap;
  else
    mp=(m-1)*31;
  pTm->tm_yday=mp+d-1;
  return 0;
}
