program MultiDocument;

{ Reads a '---' separated file with ParseYAMLAll, then writes some documents back.
  Each document keeps its markers: the Deployment started with '---' in the file.
  Pass an output path to write the filtered documents directly to a file.

  Output:
    3 documents:
      Namespace  shop
      Deployment web
      Service    web
    without the namespace:
    ---
    kind: Deployment
    name: web
    replicas: 3
    ---
    kind: Service
    name: web
    port: 80 }

{$mode objfpc}{$H+}

uses
  Classes, SysUtils, YAML;

var
  Stream: TYAMLStream;
  Doc: TYAMLDocument;
  Destination: TFileStream;
  I: Integer;
begin
  Stream := ParseYAMLAllFromFile(ExtractFilePath(ParamStr(0)) + 'resources.yaml');
  try
    WriteLn(Stream.Count, ' documents:');
    for Doc in Stream do
      WriteLn(Format('  %-10s %s', [Doc.GetString(['kind']), Doc.GetString(['name'])]));

    { Extract takes a document out of the stream; the caller then owns it }
    for I := Stream.Count - 1 downto 0 do
      if Stream[I].GetString(['kind']) = 'Namespace' then
        Stream.Extract(I).Free;

    if ParamCount = 0 then
    begin
      WriteLn('without the namespace:');
      Write(SerializeYAML(Stream));
    end
    else
    begin
      Destination := TFileStream.Create(ParamStr(1), fmCreate);
      try
        SerializeYAMLAllToStream(Stream, Destination);
      finally
        Destination.Free;
      end;
    end;
  finally
    Stream.Free;
  end;
end.
