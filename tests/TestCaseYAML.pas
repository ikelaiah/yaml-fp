unit TestCaseYAML;

{$mode objfpc}{$H+}{$J-}

interface

uses
  SysUtils, fpcunit, testregistry, YAML, YAML.Types;

type
  TYAMLTestCase = class(TTestCase)
  published
    { Scaffold }
    procedure Test01_VersionConstants;
    procedure Test02_ParserExceptionMessage;
    procedure Test03_ParserExceptionPosition;
    procedure Test04_ExceptionHierarchy;
  end;

implementation

procedure TYAMLTestCase.Test01_VersionConstants;
begin
  AssertEquals('Spec version', '1.2.2', YAMLSpecVersion);
  AssertTrue('Release version is set', YAMLFPVersion <> '');
end;

procedure TYAMLTestCase.Test02_ParserExceptionMessage;
var
  E: EYAMLParserException;
begin
  E := EYAMLParserException.Create('mapping values are not allowed here', YAMLMark(3, 7, 25));
  try
    AssertEquals('mapping values are not allowed here at line 3, column 7', E.Message);
  finally
    E.Free;
  end;
end;

procedure TYAMLTestCase.Test03_ParserExceptionPosition;
var
  E: EYAMLParserException;
begin
  E := EYAMLParserException.Create('bad indentation', YAMLMark(12, 4, 180));
  try
    AssertEquals('Reason', 'bad indentation', E.Reason);
    AssertEquals('Line', 12, E.Line);
    AssertEquals('Column', 4, E.Column);
    AssertEquals('Offset', 180, E.Mark.Offset);
  finally
    E.Free;
  end;
end;

procedure TYAMLTestCase.Test04_ExceptionHierarchy;
begin
  try
    raise EYAMLParserException.Create('oops', YAMLMark(1, 1));
  except
    on E: EYAMLException do
      AssertTrue('Parser error is an EYAMLException', E is EYAMLParserException);
  end;
  try
    raise EYAMLEmitterException.Create('oops');
  except
    on E: EYAMLException do
      AssertTrue('Emitter error is an EYAMLException', E is EYAMLEmitterException);
  end;
end;

initialization
  RegisterTest(TYAMLTestCase);

end.
