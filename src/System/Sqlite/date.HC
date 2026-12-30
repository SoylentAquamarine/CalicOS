//date.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

CSqAnon26681 aXformType[6];
U16 getDigits_aMx[6]=
{
 12,14,24,31,59,14712};
CFuncDef sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[10];

//Convert zDate into one or more integers according to the conversion
//specifier zFormat.
//zFormat[] contains 4 characters for each integer converted, except for
//the last integer which is specified by three characters.  The meaning
//of a four-character format specifiers ABCD is:
//   A:   number of digits to convert.  Always "2" or "4".
//   B:   minimum value.  Always "0" or "1".
//   C:   maximum value, decoded as:
//          a:  12
//          b:  14
//          c:  24
//          d:  31
//          e:  59
//          f:  9999
//   D:   the separator character, or \000 to indicate this is the
//        last number to convert.
//Example:  To translate an ISO-8601 date YYYY-MM-DD, the format would
//be "40f-21a-20c".  The "40f-" indicates the 4-digit year followed by "-".
//The "21a-" indicates the 2-digit month followed by "-".  The "20c" indicates
//the 2-digit day which is the last integer in the set.
//The function returns the number of successful conversions.
I32 getDigits(U8 *zDate, U8 *zFormat, ...)
{
  // The aMx[] array translates the 3rd character of each format
  //spec into a max size:    a   b   c   d   e      f
  I64 *ap;
  I64 cnt = 0;
  I64 nextC;
  ap = argv;
  do {
    U8 noreg N = zFormat[0] - '0';
    I64 min = (zFormat[1] - '0') & 0xFF;
    I64 val = 0;
    I64 max;

    //assert( zFormat[2]>='a' && zFormat[2]<='f' );
    max = getDigits_aMx[zFormat[2] - 'a'];
    nextC = zFormat[3];
    val = 0;
    while (N--) {
      if (!(sqlite3CtypeMap[*zDate] & 4)) {
        goto end_getDigits;
      }
      val = val*10 + *zDate - '0';
      zDate++;
    }
    if (val < min || val > max || (nextC != 0 && nextC != *zDate)) {
      goto end_getDigits;
    }
    **SqPtr(ap++)(I32 **) = val;
    zDate++;
    cnt++;
    zFormat += 4;
  } while (nextC);
end_getDigits:
  no_warn argc;
  return cnt;
}

//Parse a timezone extension on the end of a date-time.
//The extension is of the form:
//       (+/-)HH:MM
//Or the "zulu" notation:
//       Z
//If the parse is successful, write the number of minutes
//of change in p->tz and return 0.  If a parser error occurs,
//return non-zero.
//A missing specifier is not considered an error.
I32 parseTimezone(U8 *zDate, CDateTime *p)
{
  I64 sgn = 0;
  I32 nHr;
  I32 nMn;
  I64 c;
  while (sqlite3CtypeMap[*zDate] & 1) {
    zDate++;
  }
  p->tz = 0;
  c = *zDate;
  if (c == '-') {
    sgn = -1;
  } else if (c == '+') {
    sgn = 1;
  } else if (c == 'Z' || c == 'z') {
    zDate++;
    p->isLocal = 0;
    p->isUtc = 1;
    goto zulu_time;
  } else {
    return c != 0;
  }
  zDate++;
  if (getDigits(zDate,"20b:20e",&nHr,&nMn) != 2) {
    return 1;
  }
  zDate += 5;
  p->tz = sgn*(nMn + nHr*60);
  if (p->tz == 0) {
    // Forum post 2025-09-17T10:12:14z
    p->isLocal = 0;
    p->isUtc = 1;
  }
zulu_time:
  while (sqlite3CtypeMap[*zDate] & 1) {
    zDate++;
  }
  return *zDate != 0;
}

//Parse times of the form HH:MM or HH:MM:SS or HH:MM:SS.FFFF.
//The HH, MM, and SS must each be exactly 2 digits.  The
//fractional seconds FFFF can be one or more digits.
//Return 1 if there is a parsing error and 0 on success.
I32 parseHhMmSs(U8 *zDate, CDateTime *p, I32 bAllowTZ)
{
  I32 h;
  I32 m;
  I32 s;
  F64 ms = 0.0;
  if (getDigits(zDate,"20c:20e",&h,&m) != 2) {
    return 1;
  }
  zDate += 5;
  if (*zDate == ':') {
    zDate++;
    if (getDigits(zDate,"20e",&s) != 1) {
      return 1;
    }
    zDate += 2;
    if (*zDate == '.' && (sqlite3CtypeMap[zDate[1]] & 4)) {
      F64 rScale = 1.0;
      zDate++;
      while (sqlite3CtypeMap[*zDate] & 4) {
        ms = ms*10.0 + ToF64(*zDate) - 48.0;
        rScale *= 10.0;
        zDate++;
      }
      ms /= rScale;
      // Truncate to avoid problems with sub-milliseconds
      //rounding. https://sqlite.org/forum/forumpost/766a2c9231
      if (SqFLt(SqF(0x3FEFF7CED916872B),ms)) {
        ms = SqF(0x3FEFF7CED916872B);
      }
    }
  } else {
    s = 0;
  }
  if (h == 24 && (m != 0 || s != 0 || SqFNe(ms,0.0))) {
    return 1;
  }
  p->validJD = 0;
  p->rawS = 0;
  p->validHMS = 1;
  p->h = h;
  p->m = m;
  p->s = ToF64(s) + ms;
  if (!bAllowTZ) {
    // Allow whitespace after a time shift, even if the TZ is disallowed
    while (sqlite3CtypeMap[*zDate] & 1) {
      zDate++;
    }
    if (zDate[0]) {
      return 1;
    }
  }
  if (parseTimezone(zDate,p)) {
    return 1;
  }
  return 0;
}

//Put the DateTime object into its error state.
U0 datetimeError(CDateTime *p)
{
  MemSet(p,0,sizeof(CDateTime));
  p->isError = 1;
}

//Convert from YYYY-MM-DD HH:MM:SS to julian day.  We always assume
//that the YYYY-MM-DD is according to the Gregorian calendar.
//Reference:  Meeus page 61
U0 computeJD(CDateTime *p)
{
  I64 Y;
  I64 M;
  I64 D;
  I64 A;
  I64 B;
  I64 X1;
  I64 X2;

  if (p->validJD) {
    return;
  }
  if (p->validYMD) {
    Y = p->Y;
    M = p->M;
    D = p->D;
  } else {
    Y = 2000;  //If no YMD specified, assume 2000-Jan-01
    M = 1;
    D = 1;
    if (p->validHMS && p->h == 24) {
      p->h = 0;
      D = 2;
    }
  }
  if (Y < -4713 || Y > 9999 || p->rawS) {
    datetimeError(p);
    return;
  }
  if (M <= 2) {
    Y--;
    M += 12;
  }
  A = (Y + 4800)/100;
  B = 38 - A + A/4;
  X1 = 36525*(Y + 4716)/100;
  X2 = 306001*(M + 1)/10000;
  p->iJD = ToI64((ToF64(X1 + X2 + D + B) - SqF(0x4097D20000000000))*86400000.0);
  p->validJD = 1;
  if (p->validHMS) {
    p->iJD += p->h*3600000 + p->m*60000 + ToI64(p->s*1000.0 + SqF(0x3FE0000000000000));
    if (p->tz) {
      p->iJD -= p->tz*60000;
      p->validYMD = 0;
      p->validHMS = 0;
      p->tz = 0;
      p->isUtc = 1;
      p->isLocal = 0;
    }
  }
}

//Return the number of dates in a specific month.
I32 daysOfMonth(I32 Y, I32 M)
{
  if ((1 << M) & 0x15aa) {
    return 31;
  } else if (M != 2) {
    return 30;
  } else if (Y%4 == 0 && (Y%100 != 0 || Y%400 == 0)) {
    return 29;
  } else {
    return 28;
  }
}

//Given the YYYY-MM-DD information current in p, determine if there
//is day-of-month overflow and set nFloor to the number of days that
//would need to be subtracted from the date in order to bring the
//date back to the end of the month.
U0 computeFloor(CDateTime *p)
{
  I64 sq_t1;
  I64 mxD;  //Maximum day number for the current month
  //assert( p->validYMD || p->isError );
  //assert( p->D>=0 && p->D<=32 );
  //assert( p->M>=0 && p->M<=12 );
  mxD = daysOfMonth(p->Y,p->M);
  if (p->D > mxD) {
    sq_t1 = p->D - mxD;
  } else {
    sq_t1 = 0;
  }
  p->nFloor = sq_t1;
}

//Parse dates of the form
//    YYYY-MM-DD HH:MM:SS.FFF
//    YYYY-MM-DD HH:MM:SS
//    YYYY-MM-DD HH:MM
//    YYYY-MM-DD
//Write the result into the DateTime structure and return 0
//on success and 1 if the input string is not a well-formed
//date.
I32 parseYyyyMmDd(U8 *zDate, CDateTime *p)
{
  I32 Y;
  I32 M;
  I32 D;
  I64 neg;

  if (zDate[0] == '-') {
    zDate++;
    neg = 1;
  } else {
    neg = 0;
  }
  if (getDigits(zDate,"40f-21a-21d",&Y,&M,&D) != 3) {
    return 1;
  }
  if (neg) {
    Y = -Y;
  }
  zDate += 10;
  while ((sqlite3CtypeMap[*zDate] & 1) || 'T' == *zDate) {
    zDate++;
  }
  if (parseHhMmSs(zDate,p,1) == 0) {
    if (p->h == 24) {
      I64 mxD = daysOfMonth(Y,M);
      p->h = 0;
      D++;
      if (D > mxD) {
        D -= mxD;
        M++;
        if (M > 12) {
          M = 1;
          Y++;
        }
      }
    }
  } else if (*zDate == 0) {
    p->validHMS = 0;
  } else {
    return 1;
  }
  p->validJD = 0;
  p->validYMD = 1;
  p->Y = Y;
  p->M = M;
  p->D = D;
  computeFloor(p);
  if (p->tz) {
    computeJD(p);
  }
  return 0;
}

//Set the time to the current time reported by the VFS.
//Return the number of errors.
I32 setDateTimeToCurrent(Csqlite3_context *context, CDateTime *p)
{
  p->iJD = sqlite3StmtCurrentTime(context);
  if (p->iJD > 0) {
    p->validJD = 1;
    p->isUtc = 1;
    p->isLocal = 0;
    clearYMD_HMS_TZ(p);
    return 0;
  } else {
    return 1;
  }
}

//Input "r" is a numeric quantity which might be a julian day number,
//or the number of seconds since 1970.  If the value if r is within
//range of a julian day number, install it as such and set validJD.
//If the value is a valid unix timestamp, put it in p->s and set p->rawS.
U0 setRawDateNumber(CDateTime *p, F64 r)
{
  p->s = r;
  p->rawS = 1;
  if (SqFLe(0.0,r) && SqFLt(r,SqF(0x41547F8B20000000))) {
    p->iJD = ToI64(r*86400000.0 + SqF(0x3FE0000000000000));
    p->validJD = 1;
  }
}

//Attempt to parse the given string into a julian day number.  Return
//the number of errors.
//The following are acceptable forms for the input string:
//     YYYY-MM-DD HH:MM:SS.FFF  +/-HH:MM
//     DDDD.DD
//     now
//In the first form, the +/-HH:MM is always optional.  The fractional
//seconds extension (the ".FFF") is optional.  The seconds portion
//(":SS.FFF") is option.  The year and date can be omitted as long
//as there is a time string.  The time string can be omitted as long
//as there is a year and date.
I32 parseDateOrTime(Csqlite3_context *context, U8 *zDate, CDateTime *p)
{
  F64 r;
  if (parseYyyyMmDd(zDate,p) == 0) {
    return 0;
  } else if (parseHhMmSs(zDate,p,1) == 0) {
    return 0;
  } else if (sqlite3StrICmp(zDate,"now") == 0 && sqlite3NotPureFunc(context)) {
    return setDateTimeToCurrent(context,p);
  } else if (sqlite3AtoF(zDate,&r) > 0) {
    setRawDateNumber(p,r);
    return 0;
  } else if ((sqlite3StrICmp(zDate,"subsec") == 0 || sqlite3StrICmp(zDate,"subsecond") == 0) &&
      sqlite3NotPureFunc(context)) {
    p->useSubsec = 1;
    return setDateTimeToCurrent(context,p);
  }
  return 1;
}

//Return TRUE if the given julian day number is within range.
//The input is the JulianDay times 86400000.
I32 validJulianDay(I64 iJD)
{
  I64 sq_t1;
  if (iJD >= 0 && iJD <= INT_464269060799999) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  return sq_t1;
}

//Compute the Year, Month, and Day from the julian day number.
U0 computeYMD(CDateTime *p)
{
  I64 Z;
  I64 alpha;
  I64 A;
  I64 B;
  I64 C;
  I64 D;
  I64 E;
  I64 X1;
  if (p->validYMD) {
    return;
  }
  if (!p->validJD) {
    p->Y = 2000;
    p->M = 1;
    p->D = 1;
  } else if (!validJulianDay(p->iJD)) {
    datetimeError(p);
    return;
  } else {
    Z = SqI32((p->iJD + 43200000)/86400000);
    alpha = SqI32(ToI64((ToF64(Z) + SqF(0x40DF4B3000000000))/SqF(0x40E1D58800000000))) - 52;
    A = Z + 1 + alpha - (alpha + 100)/4 + 25;
    B = A + 1524;
    C = SqI32(ToI64((ToF64(B) - SqF(0x405E866666666666))/SqF(0x4076D40000000000)));
    D = 36525*(C & 32767)/100;
    E = SqI32(ToI64(ToF64(B - D)/SqF(0x403E99A027525461)));
    X1 = SqI32(ToI64(SqF(0x403E99A027525461)*ToF64(E)));
    p->D = B - D - X1;
    if (E < 14) {
      p->M = E - 1;
    } else {
      p->M = E - 13;
    }
    if (p->M > 2) {
      p->Y = C - 4716;
    } else {
      p->Y = C - 4715;
    }
  }
  p->validYMD = 1;
}

//Compute the Hour, Minute, and Seconds from the julian day number.
U0 computeHMS(CDateTime *p)
{
  I64 day_ms;
  I64 day_min;  //milliseconds, minutes into the day
  if (p->validHMS) {
    return;
  }
  computeJD(p);
  day_ms = SqI32((p->iJD + 43200000)%86400000);
  p->s = ToF64(day_ms%60000)/1000.0;
  day_min = day_ms/60000;
  p->m = day_min%60;
  p->h = day_min/60;
  p->rawS = 0;
  p->validHMS = 1;
}

//Compute both YMD and HMS
U0 computeYMD_HMS(CDateTime *p)
{
  computeYMD(p);
  computeHMS(p);
}

//Clear the YMD and HMS and the TZ
U0 clearYMD_HMS_TZ(CDateTime *p)
{
  p->validYMD = 0;
  p->validHMS = 0;
  p->tz = 0;
}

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

//Assuming the input DateTime is UTC, move it to its localtime equivalent.
I32 toLocaltime(CDateTime *p, Csqlite3_context *pCtx)
{
  I64 t;
  Ctm sLocal;
  I64 iYearDiff;

  // Initialize the contents of sLocal to avoid a compiler warning.
  MemSet(&sLocal,0,sizeof(Ctm));

  computeJD(p);
  if (!validJulianDay(p->iJD)) {
    // There is no local time for a date that is out of range
    datetimeError(p);
    return SQLITE_OK;
  }
  if (p->iJD < 2108667600*100000 || p->iJD > 2130141456*100000) {
    // 2038-01-18
    // EVIDENCE-OF: R-55269-29598 The localtime_r() C function normally only
    //works for years between 1970 and 2037. For dates outside this range,
    //SQLite attempts to map the year into an equivalent year within this
    //range, do the calculation, then map the year back.
    CDateTime x;
    MemCpy(&x,p,sizeof(CDateTime));
    computeYMD_HMS(&x);
    iYearDiff = 2000 + x.Y%4 - x.Y;
    x.Y += iYearDiff;
    x.validJD = 0;
    computeJD(&x);
    t = x.iJD/1000 - 21086676*10000;
  } else {
    iYearDiff = 0;
    t = p->iJD/1000 - 21086676*10000;
  }
  if (osLocaltime(&t,&sLocal)) {
    sqlite3_result_error(pCtx,"local time unavailable",-1);
    return SQLITE_ERROR;
  }
  p->Y = sLocal.tm_year + 1900 - iYearDiff;
  p->M = sLocal.tm_mon + 1;
  p->D = sLocal.tm_mday;
  p->h = sLocal.tm_hour;
  p->m = sLocal.tm_min;
  p->s = ToF64(sLocal.tm_sec) + ToF64(p->iJD%1000)*SqF(0x3F50624DD2F1A9FC);
  p->validYMD = 1;
  p->validHMS = 1;
  p->validJD = 0;
  p->rawS = 0;
  p->tz = 0;
  p->isError = 0;
  return SQLITE_OK;
}

//If the DateTime p is raw number, try to figure out if it is
//a julian day number of a unix timestamp.  Set the p value
//appropriately.
U0 autoAdjustDate(CDateTime *p)
{
  if (!p->rawS || p->validJD) {
    p->rawS = 0;
  } else if (SqFLe(ToF64(-0x141C1D4*10000),p->s) && SqFLe(p->s,ToF64(25340230*10000 + 799))) {
    //  9999-12-31 23:59:59
    F64 r = p->s*1000.0 + 210866760000000.0;
    clearYMD_HMS_TZ(p);
    p->iJD = ToI64(r + SqF(0x3FE0000000000000));
    p->validJD = 1;
    p->rawS = 0;
  }
}

//Process a modifier to a date-time stamp.  The modifiers are
//as follows:
//    NNN days
//    NNN hours
//    NNN minutes
//    NNN.NNNN seconds
//    NNN months
//    NNN years
//    +/-YYYY-MM-DD HH:MM:SS.SSS
//    ceiling
//    floor
//    start of month
//    start of year
//    start of week
//    start of day
//    weekday N
//    unixepoch
//    auto
//    localtime
//    utc
//    subsec
//    subsecond
//Return 0 on success and 1 if there is any kind of error. If the error
//is in a system call (i.e. localtime()), then an error message is written
//to context pCtx. If the error is an unrecognized modifier, no error is
//written to pCtx.
I32 parseModifier(Csqlite3_context *pCtx, U8 *z, I32 n, CDateTime *p, I32 idx)
{
  I64 rc = 1;
  F64 r;
  switch (sqlite3UpperToLower[z[0]]) {
    case 'a':
    {
      //   auto

      //If rawS is available, then interpret as a julian day number, or
      //a unix timestamp, depending on its magnitude.
      if (sqlite3_stricmp(z,"auto") == 0) {
        if (idx > 1) {
          return 1;
        }  //IMP: R-33611-57934
        autoAdjustDate(p);
        rc = 0;
      }
      break;
    }
    case 'c':
    {
      //   ceiling

      //Resolve day-of-month overflow by rolling forward into the next
      //month.  As this is the default action, this modifier is really
      //a no-op that is only included for symmetry.  See "floor".
      if (sqlite3_stricmp(z,"ceiling") == 0) {
        computeJD(p);
        clearYMD_HMS_TZ(p);
        rc = 0;
        p->nFloor = 0;
      }
      break;
    }
    case 'e':
    {
      //   end of day
      //   end of month
      //   end of year

      //Move the date forwards to the last millisecond of the current
      //day, month or year.
      if (sqlite3_strnicmp(z,"end of ",7) != 0) {
        break;
      }
      if (!p->validJD && !p->validYMD && !p->validHMS) {
        break;
      }
      z += 7;
      computeYMD(p);
      p->validHMS = 1;
      p->h = 23;
      p->m = 59;
      p->s = SqF(0x404DFFDF3B645A1D);
      p->rawS = 0;
      p->tz = 0;
      p->validJD = 0;
      if (sqlite3_stricmp(z,"month") == 0) {
        // Set the day directly, as the first day of the next month
        //is out of range for December of 9999.
        p->D = daysOfMonth(p->Y,p->M);
        p->nFloor = 0;
        rc = 0;
      } else if (sqlite3_stricmp(z,"year") == 0) {
        p->M = 12;
        p->D = 31;
        p->nFloor = 0;
        rc = 0;
      } else if (sqlite3_stricmp(z,"day") == 0) {
        rc = 0;
      }
      break;
    }
    case 'f':
    {
      //   floor

      //Resolve day-of-month overflow by rolling back to the end of the
      //previous month.
      if (sqlite3_stricmp(z,"floor") == 0) {
        computeJD(p);
        p->iJD -= p->nFloor*86400000;
        p->nFloor = 0;
        clearYMD_HMS_TZ(p);
        rc = 0;
      }
      break;
    }
    case 'j':
    {
      //   julianday

      //Always interpret the prior number as a julian-day value.  If this
      //is not the first modifier, or if the prior argument is not a numeric
      //value in the allowed range of julian day numbers understood by
      //SQLite (0..5373484.5) then the result will be NULL.
      if (sqlite3_stricmp(z,"julianday") == 0) {
        if (idx > 1) {
          return 1;
        }  //IMP: R-31176-64601
        if (p->validJD && p->rawS) {
          rc = 0;
          p->rawS = 0;
        }
      }
      break;
    }
    case 'l':
    {
      //    localtime

      //Assuming the current time value is UTC (a.k.a. GMT), shift it to
      //show local time.
      if (sqlite3_stricmp(z,"localtime") == 0 && sqlite3NotPureFunc(pCtx)) {
        if (p->isLocal) {
          rc = SQLITE_OK;
        } else {
          rc = toLocaltime(p,pCtx);
        }
        p->isUtc = 0;
        p->isLocal = 1;
      }
      break;
    }
    case 'u':
    {
      //   unixepoch

      //Treat the current value of p->s as the number of
      //seconds since 1970.  Convert to a real julian day number.
      if (sqlite3_stricmp(z,"unixepoch") == 0 && p->rawS) {
        if (idx > 1) {
          return 1;
        }  //IMP: R-49255-55373
        r = p->s*1000.0 + 210866760000000.0;
        if (SqFLe(0.0,r) && SqFLt(r,464269060800000.0)) {
          clearYMD_HMS_TZ(p);
          p->iJD = ToI64(r + SqF(0x3FE0000000000000));
          p->validJD = 1;
          p->rawS = 0;
          rc = 0;
        }
      } else if (sqlite3_stricmp(z,"utc") == 0 && sqlite3NotPureFunc(pCtx)) {
        if (p->isUtc == 0) {
          I64 iOrigJD;  //Original localtime
          I64 iGuess;  //Guess at the corresponding utc time
          I64 cnt = 0;  //Safety to prevent infinite loop
          I64 iErr;  //Guess is off by this much
          I64 useSubsec;  //Saved subseconds flag

          useSubsec = p->useSubsec;
          computeJD(p);
          iGuess = iOrigJD = p->iJD;
          iErr = 0;
          do {
            CDateTime new;
            MemSet(&new,0,sizeof(CDateTime));
            iGuess -= iErr;
            new.iJD = iGuess;
            new.validJD = 1;
            rc = toLocaltime(&new,pCtx);
            if (rc) {
              return rc;
            }
            if (new.isError) {
              datetimeError(p);
              return SQLITE_OK;
            }
            computeJD(&new);
            iErr = new.iJD - iOrigJD;
          } while (iErr && cnt++ < 3);
          MemSet(p,0,sizeof(CDateTime));
          p->iJD = iGuess;
          p->validJD = 1;
          p->isUtc = 1;
          p->isLocal = 0;
          p->useSubsec = useSubsec & 0xFFFFFFFF & 0x1;
        }
        rc = SQLITE_OK;
      }
      break;
    }
    case 'w':
    {
      //   weekday N
      //   weekday -N

      //Move the date forward (for N>=0) or backward (for N<=-0) to the
      //same time on the next/previous occurrence of weekday abs(N)
      //where 0==Sunday, 1==Monday, and so forth.  If the date is already
      //on the appropriate weekday, this is a no-op.
      if (sqlite3_strnicmp(z,"weekday ",8) == 0 && sqlite3AtoF(&z[8],&r) > 0 && SqFLe(-6.0,r) &&
          SqFLe(r,6.0) && sqlite3RealSameAsInt(r,SqI32(n = SqI32(ToI64(r))))) {
        I64 Z;
        computeYMD_HMS(p);
        p->tz = 0;
        p->validJD = 0;
        computeJD(p);
        Z = (p->iJD + 129600000)/86400000%7;
        if (n < 0) {
          n = -n;
        }
        if (Z != n) {
          if (Z > n) {
            Z -= 7;
          }
          p->iJD += (n - Z)*86400000;
          if (SqStrChr(z + 8,'-') != 0) {
            p->iJD -= 7*86400000;
          }
        }
        clearYMD_HMS_TZ(p);
        p->nFloor = 0;
        rc = 0;
      }
      break;
    }
    case 's':
    {
      //   start of day
      //   start of month
      //   start of year

      //Move the date backwards to the beginning of the current day,
      //or month or year.

      //   subsecond
      //   subsec

      //Show subsecond precision in the output of datetime() and
      //unixepoch() and strftime('%s').
      if (sqlite3_strnicmp(z,"start of ",9) != 0) {
        if (sqlite3_stricmp(z,"subsec") == 0 || sqlite3_stricmp(z,"subsecond") == 0) {
          p->useSubsec = 1;
          rc = 0;
        }
        break;
      }
      if (!p->validJD && !p->validYMD && !p->validHMS) {
        break;
      }
      z += 9;
      computeYMD(p);
      p->validHMS = 1;
      p->m = 0;
      p->h = p->m;
      p->s = 0.0;
      p->rawS = 0;
      p->tz = 0;
      p->validJD = 0;
      if (sqlite3_stricmp(z,"month") == 0) {
        p->D = 1;
        p->nFloor = 0;
        rc = 0;
      } else if (sqlite3_stricmp(z,"year") == 0) {
        p->M = 1;
        p->D = 1;
        p->nFloor = 0;
        rc = 0;
      } else if (sqlite3_stricmp(z,"day") == 0) {
        rc = 0;
      }
      break;
    }
    case '+':
    case '-':
    case '0':
    case '1':
    case '2':
    case '3':
    case '4':
    case '5':
    case '6':
    case '7':
    case '8':
    case '9':
    {
      F64 rRounder;
      I64 i;
      I64 rx;
      I32 Y;
      I32 M;
      I32 D;
      I32 h;
      I32 m;
      I64 x;
      U8 *z2 = z;
      U8 *zCopy;
      Csqlite3 *db = sqlite3_context_db_handle(pCtx);
      I64 z0 = z[0];
      for (n = 1; z[n]; n++) {
        if (z[n] == ':') {
          break;
        }
        if (sqlite3CtypeMap[z[n]] & 1) {
          break;
        }
        if (z[n] == '-') {
          if (n == 5 && getDigits(&z[1],"40f",&Y) == 1) {
            break;
          }
          if (n == 6 && getDigits(&z[1],"50f",&Y) == 1) {
            break;
          }
        }
      }
      zCopy = sqlite3DbStrNDup(db,z,n);
      if (zCopy == 0) {
        break;
      }
      rx = sqlite3AtoF(zCopy,&r) <= 0;
      sqlite3DbFree(db,zCopy);
      if (rx) {
        //assert( rc==1 );
        break;
      }
      if (z[n] == '-') {
        // A modifier of the form (+|-)YYYY-MM-DD adds or subtracts the
        //specified number of years, months, and days.  MM is limited to
        //the range 0-11 and DD is limited to 0-30.
        if (z0 != '+' && z0 != '-') {
          break;
        }  //Must start with +/-
        if (n == 5) {
          if (getDigits(&z[1],"40f-20a-20d",&Y,&M,&D) != 3) {
            break;
          }
        } else {
          //assert( n==6 );
          if (getDigits(&z[1],"50f-20a-20d",&Y,&M,&D) != 3) {
            break;
          }
          z++;
        }
        if (M >= 12) {
          break;
        }  //M range 0..11
        if (D >= 31) {
          break;
        }  //D range 0..30
        computeYMD_HMS(p);
        p->validJD = 0;
        if (z0 == '-') {
          p->Y -= Y;
          p->M -= M;
          D = -D;
        } else {
          p->Y += Y;
          p->M += M;
        }
        if (p->M > 0) {
          x = (p->M - 1)/12;
        } else {
          x = (p->M - 12)/12;
        }
        p->Y += x;
        p->M -= x*12;
        computeFloor(p);
        computeJD(p);
        p->validHMS = 0;
        p->validYMD = 0;
        p->iJD += D*86400000;
        if (z[11] == 0) {
          rc = 0;
          break;
        }
        if ((sqlite3CtypeMap[z[11]] & 1) && getDigits(&z[12],"20c:20e",&h,&m) == 2) {
          z2 = &z[12];
          n = 2;
        } else {
          break;
        }
      }
      if (z2[n] == ':') {
        // A modifier of the form (+|-)HH:MM:SS.FFF adds (or subtracts) the
        //specified number of hours, minutes, seconds, and fractional seconds
        //to the time.  The ".FFF" may be omitted.  The ":SS.FFF" may be
        //omitted.

        CDateTime tx;
        I64 day;
        I64 is24hr;  //1 for a shift of exactly 24:00
        I64 bTimeOnly = z2 == z;
        // This is not the HH:MM tail of a
        //+/-YYYY-MM-DD HH:MM shift, whose own
        //nFloor must survive (e0fe679e7c)
        if (!(sqlite3CtypeMap[*z2] & 4)) {
          z2++;
        }
        MemSet(&tx,0,sizeof(CDateTime));
        if (parseHhMmSs(z2,&tx,0)) {
          break;  //HH:MM:SS.FFF failed to parse
        }
        is24hr = tx.h == 24;
        computeJD(&tx);
        tx.iJD -= 43200000;
        day = tx.iJD/86400000;
        tx.iJD -= day*86400000;
        if (is24hr) {
          tx.iJD += 86400000;
        }
        if (z0 == '-') {
          tx.iJD = -tx.iJD;
        }
        computeJD(p);
        clearYMD_HMS_TZ(p);
        p->iJD += tx.iJD;
        if (bTimeOnly) {
          p->nFloor = 0;
        }
        rc = 0;
        break;
      }

      // If control reaches this point, it means the transformation is
      //one of the forms like "+NNN days".
      z += n;
      while (sqlite3CtypeMap[*z] & 1) {
        z++;
      }
      n = sqlite3Strlen30(z);
      if (n < 3 || n > 10) {
        break;
      }
      if (sqlite3UpperToLower[z[n - 1]] == 's') {
        n--;
      }
      computeJD(p);
      //assert( rc==1 );
      if (SqFLt(r,0.0)) {
        rRounder = -SqF(0x3FE0000000000000);
      } else {
        rRounder = SqF(0x3FE0000000000000);
      }
      p->nFloor = 0;
      for (i = 0; i < 6*sizeof(CSqAnon26681)/sizeof(CSqAnon26681); i++) {
        if ((aXformType[i].nName | 0) == n && sqlite3_strnicmp(aXformType[i].zName,z,n) == 0 &&
            SqFLt(-aXformType[i].rLimit,r) && SqFLt(r,aXformType[i].rLimit)) {
          switch (i) {
            case 4:
            {
              // Special processing to add months
              //assert( strcmp(aXformType[4].zName,"month")==0 );
              computeYMD_HMS(p);
              p->M += SqI32(ToI64(r));
              if (p->M > 0) {
                x = (p->M - 1)/12;
              } else {
                x = (p->M - 12)/12;
              }
              p->Y += x;
              p->M -= x*12;
              computeFloor(p);
              p->validJD = 0;
              r -= ToF64(SqI32(ToI64(r)));
              break;
            }
            case 5:
            {
              // Special processing to add years
              I64 y = SqI32(ToI64(r));
              //assert( strcmp(aXformType[5].zName,"year")==0 );
              computeYMD_HMS(p);
              //assert( p->M>=0 && p->M<=12 );
              p->Y += y;
              computeFloor(p);
              p->validJD = 0;
              r -= ToF64(SqI32(ToI64(r)));
              break;
            }
          }
          computeJD(p);
          p->iJD += ToI64(r*1000.0*aXformType[i].rXform + rRounder);
          rc = 0;
          break;
        }
      }
      clearYMD_HMS_TZ(p);
      break;
    }
    default:
    {
      break;
    }
  }
  return rc;
}

//Process time function arguments.  argv[0] is a date-time stamp.
//argv[1] and following are modifiers.  Parse them all and write
//the resulting time into the DateTime structure p.  Return 0
//on success and 1 if there are any errors.
//If there are zero parameters (if even argv[0] is undefined)
//then assume a default value of "now" for argv[0].
I32 isDate(Csqlite3_context *context, I32 argc_, CMem **argv_, CDateTime *p)
{
  I64 i;
  I64 n;
  U8 *z;
  I64 eType;
  MemSet(p,0,sizeof(CDateTime));
  if (argc_ == 0) {
    if (!sqlite3NotPureFunc(context)) {
      return 1;
    }
    return setDateTimeToCurrent(context,p);
  }
  if ((eType = sqlite3_value_type(argv_[0])) == SQLITE_FLOAT || eType == SQLITE_INTEGER) {
    setRawDateNumber(p,sqlite3_value_double(argv_[0]));
  } else {
    z = sqlite3_value_text(argv_[0]);
    if (!z || parseDateOrTime(context,z,p)) {
      return 1;
    }
  }
  for (i = 1; i < argc_; i++) {
    z = sqlite3_value_text(argv_[i]);
    n = sqlite3_value_bytes(argv_[i]);
    if (z == 0 || parseModifier(context,z,n,p,i)) {
      return 1;
    }
    if (p->isError) {
      return 1;
    }
  }
  computeJD(p);
  if (p->isError || !validJulianDay(p->iJD)) {
    return 1;
  }
  if (p->validYMD && p->D > 28) {
    // Make sure a YYYY-MM-DD is normalized.
    //Example: 2023-02-31 -> 2023-03-03
    //assert( p->validJD );
    p->validYMD = 0;
  }
  return 0;
}

//   julianday( TIMESTRING, MOD, MOD, ...)
//Return the julian day number of the date specified in the arguments
U0 juliandayFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  CDateTime x;
  if (isDate(context,argc_,argv_,&x) == 0) {
    computeJD(&x);
    sqlite3_result_double(context,ToF64(x.iJD)/86400000.0);
  }
}

//   unixepoch( TIMESTRING, MOD, MOD, ...)
//Return the number of seconds (including fractional seconds) since
//the unix epoch of 1970-01-01 00:00:00 GMT.
U0 unixepochFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  CDateTime x;
  if (isDate(context,argc_,argv_,&x) == 0) {
    computeJD(&x);
    if (x.useSubsec) {
      sqlite3_result_double(context,ToF64(x.iJD - 21086676*10000000)/1000.0);
    } else {
      sqlite3_result_int64(context,x.iJD/1000 - 21086676*10000);
    }
  }
}

//   datetime( TIMESTRING, MOD, MOD, ...)
//Return YYYY-MM-DD HH:MM:SS
U0 datetimeFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  CDateTime x;
  if (isDate(context,argc_,argv_,&x) == 0) {
    I64 Y;
    I64 s;
    I64 n;
    U8 zBuf[32];
    computeYMD_HMS(&x);
    Y = x.Y;
    if (Y < 0) {
      Y = -Y;
    }
    zBuf[1] = '0' + Y/1000%10;
    zBuf[2] = '0' + Y/100%10;
    zBuf[3] = '0' + Y/10%10;
    zBuf[4] = '0' + Y%10;
    zBuf[5] = '-';
    zBuf[6] = '0' + x.M/10%10;
    zBuf[7] = '0' + x.M%10;
    zBuf[8] = '-';
    zBuf[9] = '0' + x.D/10%10;
    zBuf[10] = '0' + x.D%10;
    zBuf[11] = ' ';
    zBuf[12] = '0' + x.h/10%10;
    zBuf[13] = '0' + x.h%10;
    zBuf[14] = ':';
    zBuf[15] = '0' + x.m/10%10;
    zBuf[16] = '0' + x.m%10;
    zBuf[17] = ':';
    if (x.useSubsec) {
      s = SqI32(ToI64(1000.0*x.s + SqF(0x3FE0000000000000)));
      zBuf[18] = '0' + s/10000%10;
      zBuf[19] = '0' + s/1000%10;
      zBuf[20] = '.';
      zBuf[21] = '0' + s/100%10;
      zBuf[22] = '0' + s/10%10;
      zBuf[23] = '0' + s%10;
      zBuf[24] = 0;
      n = 24;
    } else {
      s = SqI32(ToI64(x.s));
      zBuf[18] = '0' + s/10%10;
      zBuf[19] = '0' + s%10;
      zBuf[20] = 0;
      n = 20;
    }
    if (x.Y < 0) {
      zBuf[0] = '-';
      sqlite3_result_text(context,zBuf,n,SQLITE_TRANSIENT);
    } else {
      sqlite3_result_text(context,&zBuf[1],n - 1,SQLITE_TRANSIENT);
    }
  }
}

//   time( TIMESTRING, MOD, MOD, ...)
//Return HH:MM:SS
U0 timeFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  CDateTime x;
  if (isDate(context,argc_,argv_,&x) == 0) {
    I64 s;
    I64 n;
    U8 zBuf[16];
    computeHMS(&x);
    zBuf[0] = '0' + x.h/10%10;
    zBuf[1] = '0' + x.h%10;
    zBuf[2] = ':';
    zBuf[3] = '0' + x.m/10%10;
    zBuf[4] = '0' + x.m%10;
    zBuf[5] = ':';
    if (x.useSubsec) {
      s = SqI32(ToI64(1000.0*x.s + SqF(0x3FE0000000000000)));
      zBuf[6] = '0' + s/10000%10;
      zBuf[7] = '0' + s/1000%10;
      zBuf[8] = '.';
      zBuf[9] = '0' + s/100%10;
      zBuf[10] = '0' + s/10%10;
      zBuf[11] = '0' + s%10;
      zBuf[12] = 0;
      n = 12;
    } else {
      s = SqI32(ToI64(x.s));
      zBuf[6] = '0' + s/10%10;
      zBuf[7] = '0' + s%10;
      zBuf[8] = 0;
      n = 8;
    }
    sqlite3_result_text(context,zBuf,n,SQLITE_TRANSIENT);
  }
}

//   date( TIMESTRING, MOD, MOD, ...)
//Return YYYY-MM-DD
U0 dateFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  CDateTime x;
  if (isDate(context,argc_,argv_,&x) == 0) {
    I64 Y;
    U8 zBuf[16];
    computeYMD(&x);
    Y = x.Y;
    if (Y < 0) {
      Y = -Y;
    }
    zBuf[1] = '0' + Y/1000%10;
    zBuf[2] = '0' + Y/100%10;
    zBuf[3] = '0' + Y/10%10;
    zBuf[4] = '0' + Y%10;
    zBuf[5] = '-';
    zBuf[6] = '0' + x.M/10%10;
    zBuf[7] = '0' + x.M%10;
    zBuf[8] = '-';
    zBuf[9] = '0' + x.D/10%10;
    zBuf[10] = '0' + x.D%10;
    zBuf[11] = 0;
    if (x.Y < 0) {
      zBuf[0] = '-';
      sqlite3_result_text(context,zBuf,11,SQLITE_TRANSIENT);
    } else {
      sqlite3_result_text(context,&zBuf[1],10,SQLITE_TRANSIENT);
    }
  }
}

//Compute the number of days after the most recent January 1.
//In other words, compute the zero-based day number for the
//current year:
//  Jan01 = 0,  Jan02 = 1, ..., Jan31 = 30, Feb01 = 31, ...
//  Dec31 = 364 or 365.
I32 daysAfterJan01(CDateTime *pDate)
{
  CDateTime jan01;
  MemCpy(&jan01,pDate,sizeof(CDateTime));
  //assert( jan01.validYMD );
  //assert( jan01.validHMS );
  //assert( pDate->validJD );
  jan01.validJD = 0;
  jan01.M = 1;
  jan01.D = 1;
  computeJD(&jan01);
  return SqI32((pDate->iJD - jan01.iJD + 43200000)/86400000);
}

//Return the number of days after the most recent Monday.
//In other words, return the day of the week according
//to this code:
//  0=Monday, 1=Tuesday, 2=Wednesday, ..., 6=Sunday.
I32 daysAfterMonday(CDateTime *pDate)
{
  //assert( pDate->validJD );
  return SqI32((pDate->iJD + 43200000)/86400000)%7;
}

//Return the number of days after the most recent Sunday.
//In other words, return the day of the week according
//to this code:
//  0=Sunday, 1=Monday, 2=Tuesday, ..., 6=Saturday
I32 daysAfterSunday(CDateTime *pDate)
{
  //assert( pDate->validJD );
  return SqI32((pDate->iJD + 129600000)/86400000)%7;
}

//Append the year Y to pStr as at least 4 digits, preceded by "-" if
//the year is negative.  This is the same format used by date() and
//datetime().
U0 appendYear(Csqlite3_str *pStr, I32 Y)
{
  if (Y < 0) {
    sqlite3_str_appendf(pStr,"-%04d",-Y);
  } else {
    sqlite3_str_appendf(pStr,"%04d",Y);
  }
}

//   strftime( FORMAT, TIMESTRING, MOD, MOD, ...)
//Return a string described by FORMAT.  Conversions as follows:
//  %d  day of month  01-31
//  %e  day of month  1-31
//  %f  ** fractional seconds  SS.SSS
//  %F  ISO date.  YYYY-MM-DD
//  %G  ISO year corresponding to %V 0000-9999.
//  %g  2-digit ISO year corresponding to %V 00-99
//  %H  hour 00-24
//  %k  hour  0-24  (leading zero converted to space)
//  %I  hour 01-12
//  %j  day of year 001-366
//  %J  ** julian day number
//  %l  hour  1-12  (leading zero converted to space)
//  %m  month 01-12
//  %M  minute 00-59
//  %p  "AM" or "PM"
//  %P  "am" or "pm"
//  %R  time as HH:MM
//  %s  seconds since 1970-01-01
//  %S  seconds 00-59
//  %T  time as HH:MM:SS
//  %u  day of week 1-7  Monday==1, Sunday==7
//  %w  day of week 0-6  Sunday==0, Monday==1
//  %U  week of year 00-53  (First Sunday is start of week 01)
//  %V  week of year 01-53  (First week containing Thursday is week 01)
//  %W  week of year 00-53  (First Monday is start of week 01)
//  %Y  year 0000-9999
//  %%  %
U0 strftimeFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  U8 *sq_t1;
  I64 sq_t2;
  U8 *sq_t3;
  U8 *sq_t4;
  U8 *sq_t5;
  U8 *sq_t6;
  CDateTime x;
  U64 i;
  U64 j;
  Csqlite3 *db;
  U8 *zFmt;
  Csqlite3_str *pRes;

  if (argc_ == 0) {
    return;
  }
  zFmt = sqlite3_value_text(argv_[0]);
  if (zFmt == 0 || isDate(context,argc_ - 1,argv_ + 1,&x)) {
    return;
  }
  db = sqlite3_context_db_handle(context);
  pRes = sqlite3_str_new(db);

  computeJD(&x);
  computeYMD_HMS(&x);
  for (i = j = 0; zFmt[i]; i++) {
    I64 cf;
    if (zFmt[i] != '%') {
      continue;
    }
    if (j < i) {
      sqlite3_str_append(pRes,zFmt + j,SqI32(i - j));
    }
    i++;
    j = i + 1;
    cf = zFmt[i];
    switch (cf) {
      case 'd':  //Fall thru
      case 'e':
      {
        if (cf == 'd') {
          sq_t1 = "%02d";
        } else {
          sq_t1 = "%2d";
        }
        sqlite3_str_appendf(pRes,sq_t1,x.D);
        break;
      }
      case 'f':
      {
        // Fractional seconds.  (Non-standard)
        F64 s = x.s;
        if (SqFLt(SqF(0x404DFFDF3B645A1D),s)) {
          s = SqF(0x404DFFDF3B645A1D);
        }
        sqlite3_str_appendf(pRes,"%06.3f",s);
        break;
      }
      case 'F':
      {
        appendYear(pRes,x.Y);
        sqlite3_str_appendf(pRes,"-%02d-%02d",x.M,x.D);
        break;
      }
      case 'G':  //Fall thru
      case 'g':
      {
        CDateTime y;
        MemCpy(&y,&x,sizeof(CDateTime));
        //assert( y.validJD );
        // Move y so that it is the Thursday in the same week as x
        y.iJD += (3 - daysAfterMonday(&x))*86400000;
        y.validYMD = 0;
        computeYMD(&y);
        if (cf == 'g') {
          if (y.Y < 0) {
            sq_t2 = -y.Y;
          } else {
            sq_t2 = y.Y;
          }
          sqlite3_str_appendf(pRes,"%02d",sq_t2%100);
        } else {
          appendYear(pRes,y.Y);
        }
        break;
      }
      case 'H':
      case 'k':
      {
        if (cf == 'H') {
          sq_t3 = "%02d";
        } else {
          sq_t3 = "%2d";
        }
        sqlite3_str_appendf(pRes,sq_t3,x.h);
        break;
      }
      case 'I':  //Fall thru
      case 'l':
      {
        I64 h = x.h;
        if (h > 12) {
          h -= 12;
        }
        if (h == 0) {
          h = 12;
        }
        if (cf == 'I') {
          sq_t4 = "%02d";
        } else {
          sq_t4 = "%2d";
        }
        sqlite3_str_appendf(pRes,sq_t4,h);
        break;
      }
      case 'j':
      {
        // Day of year.  Jan01==1, Jan02==2, and so forth
        sqlite3_str_appendf(pRes,"%03d",daysAfterJan01(&x) + 1);
        break;
      }
      case 'J':
      {
        // Julian day number.  (Non-standard)
        sqlite3_str_appendf(pRes,"%.16g",ToF64(x.iJD)/86400000.0);
        break;
      }
      case 'm':
      {
        sqlite3_str_appendf(pRes,"%02d",x.M);
        break;
      }
      case 'M':
      {
        sqlite3_str_appendf(pRes,"%02d",x.m);
        break;
      }
      case 'p':  //Fall thru
      case 'P':
      {
        if (x.h >= 12) {
          if (cf == 'p') {
            sq_t5 = "PM";
          } else {
            sq_t5 = "pm";
          }
          sqlite3_str_append(pRes,sq_t5,2);
        } else {
          if (cf == 'p') {
            sq_t6 = "AM";
          } else {
            sq_t6 = "am";
          }
          sqlite3_str_append(pRes,sq_t6,2);
        }
        break;
      }
      case 'R':
      {
        sqlite3_str_appendf(pRes,"%02d:%02d",x.h,x.m);
        break;
      }
      case 's':
      {
        if (x.useSubsec) {
          sqlite3_str_appendf(pRes,"%.3f",ToF64(x.iJD - 21086676*10000000)/1000.0);
        } else {
          I64 iS = x.iJD/1000 - 21086676*10000;
          sqlite3_str_appendf(pRes,"%lld",iS);
        }
        break;
      }
      case 'S':
      {
        sqlite3_str_appendf(pRes,"%02d",SqI32(ToI64(x.s)));
        break;
      }
      case 'T':
      {
        sqlite3_str_appendf(pRes,"%02d:%02d:%02d",x.h,x.m,SqI32(ToI64(x.s)));
        break;
      }
      case 'u':  //Day of week.  1 to 7.  Monday==1, Sunday==7
      case 'w':
      {
        // Day of week.  0 to 6.  Sunday==0, Monday==1
        I64 c = ((daysAfterSunday(&x) & 0xFF) + '0') & 0xFF;
        if (c == '0' && cf == 'u') {
          c = '7';
        }
        sqlite3_str_appendchar(pRes,1,c);
        break;
      }
      case 'U':
      {
        // Week num. 00-53. First Sun of the year is week 01
        sqlite3_str_appendf(pRes,"%02d",(daysAfterJan01(&x) - daysAfterSunday(&x) + 7)/7);
        break;
      }
      case 'V':
      {
        // Week num. 01-53. First week with a Thur is week 01
        MemCpy(&y,&x,sizeof(CDateTime));
        // Adjust y so that is the Thursday in the same week as x
        //assert( y.validJD );
        y.iJD += (3 - daysAfterMonday(&x))*86400000;
        y.validYMD = 0;
        computeYMD(&y);
        sqlite3_str_appendf(pRes,"%02d",daysAfterJan01(&y)/7 + 1);
        break;
      }
      case 'W':
      {
        // Week num. 00-53. First Mon of the year is week 01
        sqlite3_str_appendf(pRes,"%02d",(daysAfterJan01(&x) - daysAfterMonday(&x) + 7)/7);
        break;
      }
      case 'Y':
      {
        appendYear(pRes,x.Y);
        break;
      }
      case '%':
      {
        sqlite3_str_appendchar(pRes,1,'%');
        break;
      }
      default:
      {
        sqlite3_str_free(pRes);
        return;
      }
    }
  }
  if (j < i) {
    sqlite3_str_append(pRes,zFmt + j,SqI32(i - j));
  }
  sqlite3_result_str(context,pRes,SQLITE_FINISH);
}

//current_time()
//This function returns the same value as time('now').
U0 ctimeFunc(Csqlite3_context *context, I32 NotUsed, CMem **NotUsed2)
{
  timeFunc(context,0,0);
  no_warn NotUsed,NotUsed2;
}

//current_date()
//This function returns the same value as date('now').
U0 cdateFunc(Csqlite3_context *context, I32 NotUsed, CMem **NotUsed2)
{
  dateFunc(context,0,0);
  no_warn NotUsed,NotUsed2;
}

//timediff(DATE1, DATE2)
//Return the amount of time that must be added to DATE2 in order to
//convert it into DATE2.  The time difference format is:
//    +YYYY-MM-DD HH:MM:SS.SSS
//The initial "+" becomes "-" if DATE1 occurs before DATE2.  For
//date/time values A and B, the following invariant should hold:
//    datetime(A) == (datetime(B, timediff(A,B))
//Both DATE arguments must be either a julian day number, or an
//ISO-8601 string.  The unix timestamps are not supported by this
//routine.
U0 timediffFunc(Csqlite3_context *context, I32 NotUsed1, CMem **argv_)
{
  I64 sign;
  I64 Y;
  I64 M;
  CDateTime d1;
  CDateTime d2;
  Csqlite3_str sRes;
  if (isDate(context,1,&argv_[0],&d1)) {
    return;
  }
  if (isDate(context,1,&argv_[1],&d2)) {
    return;
  }
  computeYMD_HMS(&d1);
  computeYMD_HMS(&d2);
  if (d1.iJD >= d2.iJD) {
    sign = '+';
    Y = d1.Y - d2.Y;
    if (Y) {
      d2.Y = d1.Y;
      d2.validJD = 0;
      computeJD(&d2);
    }
    M = d1.M - d2.M;
    if (M < 0) {
      Y--;
      M += 12;
    }
    if (M != 0) {
      d2.M = d1.M;
      d2.validJD = 0;
      computeJD(&d2);
    }
    while (d1.iJD < d2.iJD) {
      M--;
      if (M < 0) {
        M = 11;
        Y--;
      }
      d2.M--;
      if (d2.M < 1) {
        d2.M = 12;
        d2.Y--;
      }
      d2.validJD = 0;
      computeJD(&d2);
    }
    d1.iJD -= d2.iJD;
    d1.iJD += 1486995408*100000;
  } else {
    // d1<d2
    sign = '-';
    Y = d2.Y - d1.Y;
    if (Y) {
      d2.Y = d1.Y;
      d2.validJD = 0;
      computeJD(&d2);
    }
    M = d2.M - d1.M;
    if (M < 0) {
      Y--;
      M += 12;
    }
    if (M != 0) {
      d2.M = d1.M;
      d2.validJD = 0;
      computeJD(&d2);
    }
    while (d1.iJD > d2.iJD) {
      M--;
      if (M < 0) {
        M = 11;
        Y--;
      }
      d2.M++;
      if (d2.M > 12) {
        d2.M = 1;
        d2.Y++;
      }
      d2.validJD = 0;
      computeJD(&d2);
    }
    d1.iJD = d2.iJD - d1.iJD;
    d1.iJD += 1486995408*100000;
  }
  clearYMD_HMS_TZ(&d1);
  computeYMD_HMS(&d1);
  sqlite3StrAccumInit(&sRes,0,0,0,100);
  sqlite3_str_appendf(&sRes,"%c%04d-%02d-%02d %02d:%02d:%06.3f",sign,Y,M,d1.D - 1,d1.h,d1.m,d1.s);
  sqlite3_result_str(context,&sRes,SQLITE_XFER);
  no_warn NotUsed1;
}

//current_timestamp()
//This function returns the same value as datetime('now').
U0 ctimestampFunc(Csqlite3_context *context, I32 NotUsed, CMem **NotUsed2)
{
  datetimeFunc(context,0,0);
  no_warn NotUsed,NotUsed2;
}

//This function registered all of the above C functions as SQL
//functions.  This should be the only routine in this file with
//external linkage.
U0 sqlite3RegisterDateTimeFunctions()
{
  sqlite3InsertBuiltinFuncs(sqlite3RegisterDateTimeFunctions_aDateTimeFuncs,
      10*sizeof(CFuncDef)/sizeof(CFuncDef));
}
;;
