from reportlab.lib.pagesizes import A4
from reportlab.platypus import SimpleDocTemplate, Table, Paragraph, Spacer, TableStyle
from reportlab.lib.styles import getSampleStyleSheet
from reportlab.lib import colors
st = getSampleStyleSheet(); P=lambda t: Paragraph(t, st["BodyText"])
def recep(path, stamp):
    doc = SimpleDocTemplate(path, pagesize=A4)
    data=[["Date réception","Qté Commandée","Qte reçue","Désignation","CIP","Stock"],
      ["28/11/2026","6","6",P("ACTISKENAN 2,5MG CPR ORO 14X1"),"3400930233337","70"],
      ["28/11/2026","8","8",P("FENTANYL 12MCG/H MYLAN D/TRANS 5"),"3400922301938","39"],
      ["30/11/2026","4","4",P("FENTANYL 25MCG/H MYLAN D/TRANS 5010340093023335121"),"3400922302300","54"],
      ["28/11/2026","1","1",P("ORAMORPH SOL BUV 10MG/5ML **BOITE DE 10**"),"3400934387258","12"]]
    t=Table(data, colWidths=[70,55,50,180,90,40]); t.setStyle(TableStyle([("GRID",(0,0),(-1,-1),0.5,colors.grey)]))
    doc.build([P("Stupéfiants réceptionnés ( G-J-Q-Produits-Date récep-Filtrer-Résult"), P("PHARMACIE TEST"), P(f"Le {stamp}"), Spacer(1,10), t])
def inv(path, stamp):
    doc = SimpleDocTemplate(path, pagesize=A4)
    data=[["Code Produit","Désignation","Nb unité / boite","Zone Géo","Dépôt","Qté boite","Qté unité","Prix","Total","TVA"],
      ["3400939104355",P("*ABSTRAL 100MCG CPR SUBLING 30 = FENTANYL GE BGR"),"30","STUPS","STUP","","30","132,680","132,68","2.1%"],
      ["3400922301938",P("*FENTANYL 12MCG/H MYLAN D/TRANS 5"),"5","STUPS","STUP","","29","5,351","31,04","2.1%"],
      ["3400927889080",P("*OXYCODONE VIATRIS LP cinq MG 28 CP"),"28","STUPS","STUP","2","5","1,290","16,31","2.1%"],
      ["3400933943998",P("SUBUTEX 8MG CPR SUBLING BT 7"),"7","STUPS","STUP","","18","11,890","30,57","2.1%"]]
    t=Table(data, colWidths=[70,150,35,35,35,30,30,45,40,30]); t.setStyle(TableStyle([("GRID",(0,0),(-1,-1),0.5,colors.grey),("FONTSIZE",(0,0),(-1,-1),7)]))
    doc.build([P(f"Inventaire du {stamp} valorisé par PAMP net"), P("Tri par désignation"), Spacer(1,10), t])
import sys
recep("recep.pdf", sys.argv[1]); inv("inv.pdf", sys.argv[2])
