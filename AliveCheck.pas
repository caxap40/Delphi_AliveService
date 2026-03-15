unit AliveCheck;

{$DEFINE SERVER}    // Компиляция для установки на сервер

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, Vcl.Graphics, Vcl.Controls, Vcl.SvcMgr, Vcl.Dialogs,
  Data.DB, MemDS, DBAccess, Uni, DASQLMonitor, UniSQLMonitor, UniProvider,
  SQLServerUniProvider, IdBaseComponent, IdComponent, IdTCPConnection,
  IdTCPClient, IdExplicitTLSClientServerBase, IdMessageClient, IdSMTPBase,
  IdSMTP, IdMessage;

type
  TEgorService = class(TService)
    UniConnection: TUniConnection;
    SQLServerUniProvider: TSQLServerUniProvider;
    UniSQLMonitor: TUniSQLMonitor;
    usLog: TUniSQL;
    uqProgs: TUniQuery;
    usMarkSended: TUniSQL;
    IdSMTP: TIdSMTP;
    IdMessage: TIdMessage;
    uqEmails: TUniQuery;
    procedure ServiceStart(Sender: TService; var Started: Boolean);
    procedure ServiceExecute(Sender: TService);
    procedure ServiceStop(Sender: TService; var Stopped: Boolean);
    procedure ServiceCreate(Sender: TObject);
    procedure ServiceDestroy(Sender: TObject);
  private
    function CheckAndSend(): Boolean;
    function SendEmailTo(Recipient: String): Boolean;
{$IFNDEF SERVER}
    procedure Log(const Msg: string);
{$ENDIF}
  public
    function GetServiceController: TServiceController; override;
  end;

const
  CONTROL_INTERVAL = 1; // Интервал проверки БД, минут
  CYCLE_QUANTUM = 1; // Внутренний цикл, секунд
var
  EgorService: TEgorService;

implementation

{$R *.dfm}

// -------------------------------------------------------------------------- //
procedure TEgorService.ServiceStart(Sender: TService; var Started: Boolean);
begin
  LogMessage('Сервис стартовал', EVENTLOG_INFORMATION_TYPE, 0, 0);
{$IFNDEF SERVER}
  Log('Сервис стартовал');
{$ENDIF}
  Started := True;
end;

// -------------------------------------------------------------------------- //
procedure TEgorService.ServiceStop(Sender: TService; var Stopped: Boolean);
begin
  LogMessage('Сервис остановлен', EVENTLOG_INFORMATION_TYPE, 0, 0);
{$IFNDEF SERVER}
  Log('Сервис остановлен');
{$ENDIF}
  Stopped := True;
end;

// -------------------------------------------------------------------------- //
procedure TEgorService.ServiceCreate(Sender: TObject);
begin
  LogMessage('Сервис создан', EVENTLOG_INFORMATION_TYPE, 0, 0);
{$IFNDEF SERVER}
  Log('Сервис создан');
{$ENDIF}
end;

// -------------------------------------------------------------------------- //
procedure TEgorService.ServiceDestroy(Sender: TObject);
begin
  LogMessage('Сервис уничтожен', EVENTLOG_INFORMATION_TYPE, 0, 0);
{$IFNDEF SERVER}
  Log('Сервис уничтожен');
{$ENDIF}
end;

// -------------------------------------------------------------------------- //
procedure TEgorService.ServiceExecute(Sender: TService);
var i: Integer;
begin
  LogMessage('Основной поток запущен', EVENTLOG_INFORMATION_TYPE, 0, 0);
{$IFNDEF SERVER}
  Log('Основной поток запущен');
{$ENDIF}
  i := MaxInt;

  repeat
    try
      if i >= CONTROL_INTERVAL*60*1000 then begin
//        Log('  Выполняется проверка');
        i := 0;
        CheckAndSend();
      end;

      Sleep(CYCLE_QUANTUM*1000);
      Inc(i, CYCLE_QUANTUM*1000);
      ServiceThread.ProcessRequests(False);

      except on E: Exception do begin
        LogMessage('* Ошибка [ServiceExecute()]: ' + E.Message, EVENTLOG_ERROR_TYPE, 0, 1);
{$IFNDEF SERVER}
        Log('* Ошибка в потоке: ' + E.Message);
{$ENDIF}
      end;
    end;
//    ReportStatus;
  until Terminated;
  LogMessage('Основной поток завершен', EVENTLOG_INFORMATION_TYPE, 0, 0);
{$IFNDEF SERVER}
  Log('Основной поток завершен');
{$ENDIF}
end;

// -------------------------------------------------------------------------- //
function TEgorService.CheckAndSend(): Boolean;
var
  MarkSended: Boolean;
begin
  Result := True;

  try
    UniConnection.Connect;

    except on E: Exception do begin
      LogMessage('* Ошибка подключения к MS SQL Server [CheckAndSend()]: ' + E.Message, EVENTLOG_ERROR_TYPE, 0, 1);
{$IFNDEF SERVER}
      Log('* Ошибка подключения к MS SQL Server [CheckAndSend()]: ' + E.Message);
{$ENDIF}
      Result := False;
      Exit;
    end;
  end;

  try
    uqProgs.Open;
    while not uqProgs.Eof do begin
      MarkSended := True;
      uqEmails.ParamByName('Kod_Grup').AsInteger := uqProgs.FieldByName('Kod_Grup').AsInteger;
      uqEmails.Open;

      while not uqEmails.Eof do begin
        var res := SendEmailTo(uqEmails.FieldByName('EMail').AsString); // отправка почты
        if not res then MarkSended := False;
        uqEmails.Next;
      end;
      uqEmails.Close;

      if MarkSended then begin
        usMarkSended.ParamByName('ID').AsInteger := uqProgs.FieldByName('ID').AsInteger;
        usMarkSended.Execute;
      end;

      uqProgs.Next;
    end;
    uqProgs.Close;

    except on E: Exception do begin
      LogMessage('* Ошибка [CheckAndSend()]: ' + E.Message, EVENTLOG_ERROR_TYPE, 0, 1);
{$IFNDEF SERVER}
      Log('* Ошибка [CheckAndSend()]: ' + E.Message);
{$ENDIF}
      Result := False;
    end;
  end;
end;

// -------------------------------------------------------------------------- //
function TEgorService.SendEmailTo(Recipient: String): Boolean;
begin
  Result := false;
//  LogMessage('Начинаем отправку почты на ' + Recipient, EVENTLOG_INFORMATION_TYPE, 0, 0);
{$IFNDEF SERVER}
  Log('   Начинаем отправку почты на ' + Recipient);
{$ENDIF}
  IdSMTP.Host := 'mail.myhost.ru';
//  IdSMTP.Port := 25; // 25 - по умолчанию
  IdSMTP.Username := 'alerts@myhost.ru';
  IdSMTP.Password := 'E45d77TMvNxYNA';

  IdMessage.Recipients.EMailAddresses := Recipient;
  IdMessage.Body.Text := uqProgs.FieldByName('Error_Message').AsString;
  IdMessage.Subject := uqProgs.FieldByName('Program').AsString + ', ' +
                       uqProgs.FieldByName('Item_Name').AsString;

  try
    IdSMTP.Connect;

    except on E: Exception do begin
      LogMessage('Ошибка подключения к SMTP серверу.'#13#10 + 'Сообщение "' + IdMessage.Subject +
          '"'#13#10'"' + IdMessage.Body.Text + '"'#13#10' на <' + Recipient + '>'#13#10 + E.Message,
          EVENTLOG_ERROR_TYPE, 0, 59);
{$IFNDEF SERVER}
      Log('*   Не удалось подключиться к SMTP серверу: ' + E.Message);
{$ENDIF}
      Exit;
    end;
  end;

  try
    if IdSMTP.Connected then begin
{$IFNDEF SERVER}
      Log('   SMTP сервер подключен');
{$ENDIF}
      IdSMTP.Send(IdMessage);
      LogMessage('Сообщение "' + IdMessage.Subject + '"'#13#10'"' + IdMessage.Body.Text +
          '"'#13#10' на <' + Recipient + '> отправлено', EVENTLOG_INFORMATION_TYPE, 0, 1);
{$IFNDEF SERVER}
      Log('   Сообщение ' +  Recipient + ' отправлено');
{$ENDIF}
      Result := true;
    end;
  finally
    if IdSMTP.Connected then IdSMTP.Disconnect(True);
  end;

end;

{$IFNDEF SERVER}
// -------------------------------------------------------------------------- //
procedure TEgorService.Log(const Msg: string);
var
  LogFile: string;
  F: TextFile;
begin
  LogFile := 'C:\Projects12\Service\AliveCheckService.log';

  try
    AssignFile(F, LogFile);
    if FileExists(LogFile) then  Append(F)
    else  Rewrite(F);

    Writeln(F, Format('%s: %s', [DateTimeToStr(Now), Msg]));
    CloseFile(F);
  except
    // Обработка ошибок записи в лог
  end;
end;
{$ENDIF}

// -------------------------------------------------------------------------- //
procedure ServiceController(CtrlCode: DWord); stdcall;
begin
  EgorService.Controller(CtrlCode);
end;

// -------------------------------------------------------------------------- //
function TEgorService.GetServiceController: TServiceController;
begin
  Result := ServiceController;
end;


end.
