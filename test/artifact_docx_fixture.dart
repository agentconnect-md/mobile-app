import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as image;

const docxMime = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
const docxHeading = 'Project update 项目更新';

Uint8List artifactDocxFixture() {
  final archive = Archive();
  void add(String path, String xml) => archive.add(ArchiveFile.bytes(path, utf8.encode(xml)));
  const office = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  add('[Content_Types].xml', '''
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="png" ContentType="image/png"/>
  <Override PartName="/word/document.xml" ContentType="$docxMime.main+xml"/>
</Types>''');
  add('_rels/.rels', '''
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rDoc" Type="$office/officeDocument" Target="word/document.xml"/>
</Relationships>''');
  add('word/_rels/document.xml.rels', '''
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rImage" Type="$office/image" Target="media/green.png"/>
  <Relationship Id="rLink" Type="$office/hyperlink" Target="https://example.test/report" TargetMode="External"/>
</Relationships>''');
  add('word/document.xml', '''
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="$office"
    xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"
    xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
  <w:body>
    <w:p><w:r><w:rPr><w:b/><w:sz w:val="38"/></w:rPr><w:t>$docxHeading</w:t></w:r></w:p>
    <w:tbl>
      <w:tblGrid><w:gridCol w:w="1800"/><w:gridCol w:w="1800"/></w:tblGrid>
      <w:tr>
        <w:tc><w:p><w:r><w:t>Status</w:t></w:r></w:p></w:tc>
        <w:tc><w:p><w:r><w:t>完成</w:t></w:r></w:p></w:tc>
      </w:tr>
    </w:tbl>
    <w:p><w:r><w:drawing><wp:inline><wp:extent cx="1828800" cy="914400"/>
      <a:graphic><a:graphicData><a:blip r:embed="rImage"/></a:graphicData></a:graphic>
    </wp:inline></w:drawing></w:r></w:p>
    <w:p><w:hyperlink r:id="rLink"><w:r><w:t>Project source</w:t></w:r></w:hyperlink></w:p>
  </w:body>
</w:document>''');
  final picture = image.Image(width: 48, height: 24);
  image.fill(picture, color: image.ColorRgb8(48, 146, 112));
  archive.add(ArchiveFile.bytes('word/media/green.png', image.encodePng(picture)));
  return ZipEncoder().encodeBytes(archive);
}
