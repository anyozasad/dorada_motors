package com.example.dorada_motors

import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.text.TextUtils
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

object ReportesComerciales {
    fun generar(data: ByteArray, formato: String): ByteArray {
        val reporte=JSONObject(data.toString(Charsets.UTF_8))
        val columnas=reporte.getJSONArray("columnas")
        val filas=reporte.getJSONArray("filas")
        require(columnas.length() in 1..8 && filas.length()<=10000)
        return when(formato){
            "pdf" -> pdf(reporte.getString("titulo"),columnas,filas)
            "xlsx" -> xlsx(columnas,filas)
            else -> throw IllegalArgumentException("Formato inválido")
        }
    }

    private fun valor(row: JSONArray, i: Int): String =
        if(row.isNull(i)) "" else row.opt(i)?.toString() ?: ""

    private fun pdf(titulo:String, columnas:JSONArray, filas:JSONArray):ByteArray {
        val doc=PdfDocument()
        val bytes=ByteArrayOutputStream()
        val paint=Paint(Paint.ANTI_ALIAS_FLAG)
        val textPaint=android.text.TextPaint(Paint.ANTI_ALIAS_FLAG)
        val ancho=842
        val alto=595
        val margin=30f
        val w=(ancho-2*margin)/columnas.length()
        fun texto(canvas:android.graphics.Canvas,s:String,x:Float,y:Float,size:Float,color:Int,bold:Boolean,width:Float){
            textPaint.color=color
            textPaint.textSize=size
            textPaint.typeface=if(bold)Typeface.DEFAULT_BOLD else Typeface.DEFAULT
            val clean=s.replace("\n"," ").replace("\r"," ")
            val visible=TextUtils.ellipsize(clean,textPaint,width,TextUtils.TruncateAt.END).toString()
            canvas.drawText(visible,x,y,textPaint)
        }
        try {
            // 26 filas por página; cabeceras y numeración se repiten.
            val paginas=maxOf(1,(filas.length()+25)/26)
            for(p in 0 until paginas){
                val page=doc.startPage(PdfDocument.PageInfo.Builder(ancho,alto,p+1).create())
                val canvas=page.canvas
                paint.color=Color.rgb(23,33,48)
                canvas.drawRect(0f,0f,ancho.toFloat(),75f,paint)
                texto(canvas,"DORADA MOTORS  /  REPORTES",margin,26f,11f,Color.rgb(230,191,87),true,780f)
                texto(canvas,titulo,margin,52f,20f,Color.WHITE,true,780f)
                paint.color=Color.rgb(240,230,207)
                canvas.drawRect(margin,90f,ancho-margin,111f,paint)
                for(i in 0 until columnas.length()) texto(canvas,valor(columnas,i).replace("_"," "),margin+i*w+5,104f,9f,Color.BLACK,true,w-10)
                if(filas.length()==0) texto(canvas,"Sin registros en este periodo.",margin,135f,11f,Color.DKGRAY,false,780f)
                for(n in 0 until minOf(26,filas.length()-p*26)){
                    val row=filas.getJSONArray(p*26+n)
                    val y=111f+n*16f
                    if(n%2==0){paint.color=Color.rgb(245,247,249);canvas.drawRect(margin,y,ancho-margin,y+16,paint)}
                    for(i in 0 until columnas.length())texto(canvas,valor(row,i),margin+i*w+5,y+11.5f,9f,Color.rgb(23,33,48),false,w-10)
                }
                texto(canvas,"Reporte interno · Página "+(p+1)+" de "+paginas,margin,570f,9f,Color.DKGRAY,false,780f)
                doc.finishPage(page)
            }
            doc.writeTo(bytes)
            return bytes.toByteArray()
        } finally {doc.close()}
    }

    private fun xml(text:String):String = text.filter { it=='\t'||it=='\n'||it=='\r'||it.code>=32 }
        .replace("&","&amp;").replace("<","&lt;").replace(">","&gt;").replace("\"","&quot;")
    private fun xlsx(columnas:JSONArray,filas:JSONArray):ByteArray {
        val ns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
        val rel="http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        val pack="http://schemas.openxmlformats.org/package/2006/relationships"
        val out=ByteArrayOutputStream()
        ZipOutputStream(out).use { zip ->
            fun entry(name:String,content:String){
                zip.putNextEntry(ZipEntry(name))
                zip.write(content.toByteArray(Charsets.UTF_8))
                zip.closeEntry()
            }
            entry("[Content_Types].xml","""<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>""")
            entry("_rels/.rels","""<Relationships xmlns="$pack"><Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/></Relationships>""")
            entry("xl/workbook.xml","""<workbook xmlns="$ns" xmlns:r="$rel"><sheets><sheet name="Reporte" sheetId="1" r:id="rId1"/></sheets></workbook>""")
            entry("xl/_rels/workbook.xml.rels","""<Relationships xmlns="$pack"><Relationship Id="rId1" Type="$rel/worksheet" Target="worksheets/sheet1.xml"/></Relationships>""")
            val sheet=StringBuilder("""<worksheet xmlns="$ns"><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><cols><col min="1" max="${columnas.length()}" width="26" customWidth="1"/></cols><sheetData>""")
            fun row(number:Int, values:JSONArray){
                sheet.append("<row r=\"").append(number).append("\">")
                for(i in 0 until columnas.length()){
                    val address=('A'+i).toString()+number
                    val value=values.opt(i)
                    if(value is Number && value.toDouble().isFinite()){
                        sheet.append("<c r=\"").append(address).append("\"><v>").append(value).append("</v></c>")
                    }else{
                        // Inline strings: user-entered text never becomes a formula.
                        sheet.append("<c r=\"").append(address).append("\" t=\"inlineStr\"><is><t xml:space=\"preserve\">")
                            .append(xml(valor(values,i))).append("</t></is></c>")
                    }
                }
                sheet.append("</row>")
            }
            row(1,columnas)
            for(i in 0 until filas.length())row(i+2,filas.getJSONArray(i))
            sheet.append("</sheetData><autoFilter ref=\"A1:").append(('A'+columnas.length()-1)).append(filas.length()+1).append("\"/></worksheet>")
            entry("xl/worksheets/sheet1.xml",sheet.toString())
        }
        return out.toByteArray()
    }
}
