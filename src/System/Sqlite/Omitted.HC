//Omitted.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.
//This file is a copy of tools/sqlite-translate/runtime/Omitted.HC, which is
//written by hand: change it there.

//Omitted.HC - what the grammar calls for the statements this version leaves out: ALTER TABLE
//and virtual tables. Written by hand: there is no original. The single-file source has the
//grammar rules but not the functions (the original with these options would call nothing
//there), so each entry says that the statement is not here, and frees what the parser hands it.
//
//After an error the parser reads no further token, but the rule being reduced goes on: the
//other functions of a statement do nothing.

#define SQ_NO_ALTER	"ALTER TABLE is not in this version"
#define SQ_NO_VTAB	"virtual tables are not in this version"


U0 sqlite3AlterAddConstraint(CParse *pParse, CSrcList *pSrc, CToken *pFirst, CToken *pName, U8 *zExpr, I32 nExpr, CExpr *pExpr)
{
  no_warn pFirst;
  no_warn pName;
  no_warn zExpr;
  no_warn nExpr;
  sqlite3ErrorMsg(pParse,SQ_NO_ALTER);
  sqlite3SrcListDelete(pParse->db,pSrc);
  sqlite3ExprDelete(pParse->db,pExpr);
}

U0 sqlite3AlterBeginAddColumn(CParse *p0, CSrcList *p1)
{
  sqlite3ErrorMsg(p0,SQ_NO_ALTER);
  sqlite3SrcListDelete(p0->db,p1);
}

U0 sqlite3AlterDropColumn(CParse *p0, CSrcList *p1, CToken *p2)
{
  no_warn p2;
  sqlite3ErrorMsg(p0,SQ_NO_ALTER);
  sqlite3SrcListDelete(p0->db,p1);
}

U0 sqlite3AlterDropConstraint(CParse *p0, CSrcList *p1, CToken *p2, CToken *p3)
{
  no_warn p2;
  no_warn p3;
  sqlite3ErrorMsg(p0,SQ_NO_ALTER);
  sqlite3SrcListDelete(p0->db,p1);
}

U0 sqlite3AlterFinishAddColumn(CParse *p0, CToken *p1)
{
  no_warn p1;
  sqlite3ErrorMsg(p0,SQ_NO_ALTER);
}

U0 sqlite3AlterRenameColumn(CParse *p0, CSrcList *p1, CToken *p2, CToken *p3)
{
  no_warn p2;
  no_warn p3;
  sqlite3ErrorMsg(p0,SQ_NO_ALTER);
  sqlite3SrcListDelete(p0->db,p1);
}

U0 sqlite3AlterRenameTable(CParse *p0, CSrcList *p1, CToken *p2)
{
  no_warn p2;
  sqlite3ErrorMsg(p0,SQ_NO_ALTER);
  sqlite3SrcListDelete(p0->db,p1);
}

U0 sqlite3AlterSetNotNull(CParse *p0, CSrcList *p1, CToken *p2, CToken *p3)
{
  no_warn p2;
  no_warn p3;
  sqlite3ErrorMsg(p0,SQ_NO_ALTER);
  sqlite3SrcListDelete(p0->db,p1);
}

U0 sqlite3RenameExprUnmap(CParse *p0, CExpr *p1)
{
  no_warn p0;
  no_warn p1;
}

U0 sqlite3RenameExprlistUnmap(CParse *p0, CExprList *p1)
{
  no_warn p0;
  no_warn p1;
}

U8 *sqlite3RenameTokenMap(CParse *p0, U8 *p1, CToken *p2)
{
  no_warn p0;
  no_warn p2;
  return p1;
}

U0 sqlite3RenameTokenRemap(CParse *p0, U8 *pTo, U8 *pFrom)
{
  no_warn p0;
  no_warn pTo;
  no_warn pFrom;
}

U0 sqlite3VtabArgExtend(CParse *p0, CToken *p1)
{
  no_warn p0;
  no_warn p1;
}

U0 sqlite3VtabArgInit(CParse *p0)
{
  no_warn p0;
}

U0 sqlite3VtabBeginParse(CParse *p0, CToken *p1, CToken *p2, CToken *p3, I32 p4)
{
  no_warn p1;
  no_warn p2;
  no_warn p3;
  no_warn p4;
  sqlite3ErrorMsg(p0,SQ_NO_VTAB);
}

U0 sqlite3VtabFinishParse(CParse *p0, CToken *p1)
{
  no_warn p0;
  no_warn p1;
}
;;
